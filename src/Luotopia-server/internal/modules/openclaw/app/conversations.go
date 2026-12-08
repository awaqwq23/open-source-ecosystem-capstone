package app

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
)

// ErrNotFound 表示会话/消息目标不存在。
var ErrNotFound = errors.New("openclaw: not found")

// ConversationService 负责会话、消息与流式增量。
type ConversationService struct {
	repo *infra.Repository
	hub  *DeltaHub
}

func NewConversationService(repo *infra.Repository, hub *DeltaHub) *ConversationService {
	return &ConversationService{repo: repo, hub: hub}
}

func (s *ConversationService) Create(ctx context.Context, userID, title string) (domain.Conversation, error) {
	now := time.Now().UTC()
	conv := domain.Conversation{
		ID: infra.NewID("conv"), UserID: userID, Title: title,
		CreatedAt: now, UpdatedAt: now,
	}
	if err := s.repo.CreateConversation(ctx, conv); err != nil {
		return domain.Conversation{}, err
	}
	return conv, nil
}

func (s *ConversationService) List(ctx context.Context, userID string) ([]domain.Conversation, error) {
	return s.repo.ListConversations(ctx, userID)
}

func (s *ConversationService) Delete(ctx context.Context, userID, id string) error {
	rows, err := s.repo.DeleteConversation(ctx, userID, id)
	if err != nil {
		return err
	}
	if rows == 0 {
		return ErrNotFound
	}
	s.hub.Close(id)
	return nil
}

func (s *ConversationService) Get(ctx context.Context, userID, id string) (domain.Conversation, error) {
	conv, ok, err := s.repo.GetConversation(ctx, userID, id)
	if err != nil {
		return domain.Conversation{}, err
	}
	if !ok {
		return domain.Conversation{}, ErrNotFound
	}
	return conv, nil
}

func (s *ConversationService) ListMessages(ctx context.Context, userID, conversationID string, afterSeq int64, limit int) ([]domain.Message, error) {
	if _, err := s.Get(ctx, userID, conversationID); err != nil {
		return nil, err
	}
	if limit <= 0 || limit > 500 {
		limit = 500
	}
	return s.repo.ListMessagesAfter(ctx, conversationID, afterSeq, limit)
}

// AppendUserMessage 写入用户消息并等待 channel 面投递。
func (s *ConversationService) AppendUserMessage(ctx context.Context, userID, conversationID, text string) (domain.Message, error) {
	conv, err := s.Get(ctx, userID, conversationID)
	if err != nil {
		return domain.Message{}, err
	}
	now := time.Now().UTC()
	content, _ := json.Marshal(domain.MessageContent{Text: text})
	message, err := s.repo.InsertMessage(ctx, domain.Message{
		ID: infra.NewID("msg"), ConversationID: conversationID,
		Role: domain.RoleUser, Content: string(content), CreatedAt: now,
	})
	if err != nil {
		return domain.Message{}, err
	}
	title := ""
	if conv.Title == "" {
		title = truncateRunes(text, 24)
	}
	if err := s.repo.TouchConversation(ctx, conversationID, now, title); err != nil {
		return domain.Message{}, err
	}
	return message, nil
}

// AppendAssistantFinal 落库完整的助手回复并清空增量缓冲。
func (s *ConversationService) AppendAssistantFinal(ctx context.Context, conversationID, runID, text string) (domain.Message, error) {
	now := time.Now().UTC()
	content, _ := json.Marshal(domain.MessageContent{Text: text})
	message, err := s.repo.InsertMessage(ctx, domain.Message{
		ID: infra.NewID("msg"), ConversationID: conversationID,
		Role: domain.RoleAssistant, Content: string(content), RunID: runID, CreatedAt: now,
	})
	if err != nil {
		return domain.Message{}, err
	}
	s.hub.Close(conversationID)
	_ = s.repo.TouchConversation(ctx, conversationID, now, "")
	return message, nil
}

// AppendThinking 把当前流式缓冲落成一条"思考"消息，并清空缓冲。
func (s *ConversationService) AppendThinking(ctx context.Context, conversationID, runID string) (domain.Message, bool, error) {
	text := strings.TrimSpace(s.hub.Peek(conversationID))
	if text == "" {
		return domain.Message{}, false, nil
	}
	now := time.Now().UTC()
	content, _ := json.Marshal(domain.MessageContent{Text: text, Kind: "thinking"})
	message, err := s.repo.InsertMessage(ctx, domain.Message{
		ID: infra.NewID("msg"), ConversationID: conversationID,
		Role: domain.RoleAssistant, Content: string(content), RunID: runID, CreatedAt: now,
	})
	if err != nil {
		return domain.Message{}, false, err
	}
	s.hub.Reset(conversationID)
	_ = s.repo.TouchConversation(ctx, conversationID, now, "")
	return message, true, nil
}

// AppendToolEvent 以 tool_call_id 为键维护工具卡片状态。
func (s *ConversationService) AppendToolEvent(ctx context.Context, conversationID, runID, toolCallID, name, phase, args, result string, isError bool) (domain.Message, error) {
	now := time.Now().UTC()
	content, _ := json.Marshal(domain.MessageContent{Name: name, Phase: phase, Args: args, Result: result, IsError: isError})
	message, err := s.repo.UpsertToolMessage(ctx, conversationID, toolCallID, runID, content, now)
	if err != nil {
		return domain.Message{}, err
	}
	_ = s.repo.TouchConversation(ctx, conversationID, now, "")
	return message, nil
}

func (s *ConversationService) AppendDelta(conversationID, text string) {
	s.hub.Append(conversationID, text)
}

// ResetDelta 清空流式缓冲（对应上游 assistant 事件的 replace 语义）。
func (s *ConversationService) ResetDelta(conversationID string) {
	s.hub.Reset(conversationID)
}

func (s *ConversationService) PeekDelta(conversationID string) string {
	return s.hub.Peek(conversationID)
}

// SubscribeDelta 订阅会话的流式增量变更。
func (s *ConversationService) SubscribeDelta(conversationID string) (<-chan struct{}, func()) {
	return s.hub.Subscribe(conversationID)
}

// PendingForGateway 返回尚未投递的用户消息（不标记已投递）。
func (s *ConversationService) PendingForGateway(ctx context.Context, limit int) ([]infra.PendingMessage, error) {
	if limit <= 0 {
		limit = 50
	}
	return s.repo.ListPendingUserMessages(ctx, limit)
}

func (s *ConversationService) MarkDispatched(ctx context.Context, ids []string) error {
	return s.repo.MarkMessagesDispatched(ctx, ids, time.Now().UTC())
}

// GetByIDForChannel 供 channel 面按 conversation 反查归属用户。
func (s *ConversationService) GetByIDForChannel(ctx context.Context, id string) (domain.Conversation, error) {
	conv, ok, err := s.repo.GetConversationByID(ctx, id)
	if err != nil {
		return domain.Conversation{}, err
	}
	if !ok {
		return domain.Conversation{}, ErrNotFound
	}
	return conv, nil
}

func truncateRunes(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return string(runes[:limit])
}
