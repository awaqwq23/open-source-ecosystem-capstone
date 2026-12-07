package app

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
)

// ErrLoginRequired 表示当前用户没有可用（或已过期）的 WHU 会话。
var ErrLoginRequired = errors.New("openclaw: whu session not available")

// ErrInvalidArgument 表示上报参数不合法。
var ErrInvalidArgument = errors.New("openclaw: invalid argument")

// noExpiry 表示托管会话不单独过期，与 App 的 WHU 会话同寿。
var noExpiry = time.Date(9999, 12, 31, 23, 59, 59, 0, time.UTC)

// SessionPayload 是加密存放在 vault 中的明文结构。
type SessionPayload struct {
	CasCookie       string `json:"cas_cookie"`
	EducationCookie string `json:"education_cookie"`
}

// VaultService 托管每个用户唯一一份 WHU 会话（最新覆盖）。
type VaultService struct {
	repo   *infra.Repository
	cipher *infra.Cipher
	ttl    time.Duration
	log    *slog.Logger
}

func NewVaultService(repo *infra.Repository, cipher *infra.Cipher, ttl time.Duration, log *slog.Logger) *VaultService {
	return &VaultService{repo: repo, cipher: cipher, ttl: ttl, log: log}
}

// Put 覆盖式写入会话；返回最新授权状态。
func (s *VaultService) Put(ctx context.Context, userID, deviceID, casCookie, educationCookie string, scopes []string, requestedTTLSeconds int) (domain.Authorization, error) {
	if strings.TrimSpace(userID) == "" {
		return domain.Authorization{}, ErrInvalidArgument
	}
	casCookie = strings.TrimSpace(casCookie)
	if casCookie == "" || !strings.Contains(casCookie, "CASTGC=") {
		return domain.Authorization{}, ErrInvalidArgument
	}
	now := time.Now().UTC()
	expiresAt := noExpiry
	if s.ttl > 0 {
		ttl := s.ttl
		if requestedTTLSeconds > 0 {
			requested := time.Duration(requestedTTLSeconds) * time.Second
			if requested < ttl {
				ttl = requested
			}
		}
		expiresAt = now.Add(ttl)
	}
	if len(scopes) == 0 {
		scopes = []string{"timetable.read", "score.read", "classroom.read"}
	}

	payload, err := json.Marshal(SessionPayload{CasCookie: casCookie, EducationCookie: strings.TrimSpace(educationCookie)})
	if err != nil {
		return domain.Authorization{}, err
	}
	ciphertext, err := s.cipher.Encrypt(payload)
	if err != nil {
		return domain.Authorization{}, err
	}

	_, existed, err := s.repo.GetSession(ctx, userID)
	if err != nil {
		return domain.Authorization{}, err
	}
	if err := s.repo.UpsertSession(ctx, domain.WhuSession{
		UserID: userID, Ciphertext: ciphertext, DeviceID: deviceID,
		Scopes: scopes, IssuedAt: now, ExpiresAt: expiresAt, UpdatedAt: now,
	}); err != nil {
		return domain.Authorization{}, err
	}
	action := domain.TokenActionGrant
	if existed {
		action = "refresh"
	}
	_ = s.repo.InsertTokenEvent(ctx, userID, action, deviceID, map[string]any{
		"scopes": scopes, "expires_at": expiresAt.Format(time.RFC3339),
	})
	if err := s.repo.UpsertSenderLink(ctx, userID, now); err != nil {
		s.log.Warn("openclaw sender 映射写入失败", slog.String("error", err.Error()))
	}
	return domain.Authorization{
		Authorized: true, DeviceID: deviceID, Scopes: scopes,
		UpdatedAt: now, ExpiresAt: expiresAt,
	}, nil
}

// Delete 撤销授权（幂等）。
func (s *VaultService) Delete(ctx context.Context, userID string) error {
	now := time.Now().UTC()
	rows, err := s.repo.DeleteSession(ctx, userID)
	if err != nil {
		return err
	}
	_ = s.repo.InsertTokenEvent(ctx, userID, domain.TokenActionRevoke, "", map[string]any{"rows": rows})
	return s.repo.RevokeSenderLink(ctx, userID, now)
}

// Authorization 返回当前授权状态；过期记录在读取时清理。
func (s *VaultService) Authorization(ctx context.Context, userID string) (domain.Authorization, error) {
	session, ok, err := s.repo.GetSession(ctx, userID)
	if err != nil {
		return domain.Authorization{}, err
	}
	if !ok {
		return domain.Authorization{}, nil
	}
	if !session.ExpiresAt.After(time.Now().UTC()) {
		_, _ = s.repo.DeleteSession(ctx, userID)
		_ = s.repo.InsertTokenEvent(ctx, userID, domain.TokenActionExpire, session.DeviceID, nil)
		return domain.Authorization{}, nil
	}
	return domain.Authorization{
		Authorized: true, DeviceID: session.DeviceID, Scopes: session.Scopes,
		UpdatedAt: session.UpdatedAt, ExpiresAt: session.ExpiresAt,
	}, nil
}

// SessionPayloadFor 返回解密后的会话；无授权或已过期返回 ErrLoginRequired。
func (s *VaultService) SessionPayloadFor(ctx context.Context, userID string) (SessionPayload, []string, time.Time, error) {
	session, ok, err := s.repo.GetSession(ctx, userID)
	if err != nil {
		return SessionPayload{}, nil, time.Time{}, err
	}
	if !ok {
		return SessionPayload{}, nil, time.Time{}, ErrLoginRequired
	}
	if !session.ExpiresAt.After(time.Now().UTC()) {
		_, _ = s.repo.DeleteSession(ctx, userID)
		_ = s.repo.InsertTokenEvent(ctx, userID, domain.TokenActionExpire, session.DeviceID, nil)
		return SessionPayload{}, nil, time.Time{}, ErrLoginRequired
	}
	plain, err := s.cipher.Decrypt(session.Ciphertext)
	if err != nil {
		return SessionPayload{}, nil, time.Time{}, err
	}
	var payload SessionPayload
	if err := json.Unmarshal(plain, &payload); err != nil {
		return SessionPayload{}, nil, time.Time{}, err
	}
	return payload, session.Scopes, session.ExpiresAt, nil
}

// SessionCookies 供 whufetch 使用的最小接口。
func (s *VaultService) SessionCookies(ctx context.Context, userID string) (string, string, error) {
	payload, _, _, err := s.SessionPayloadFor(ctx, userID)
	if err != nil {
		return "", "", err
	}
	return payload.CasCookie, payload.EducationCookie, nil
}
