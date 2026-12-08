package infra

import (
	"context"
	"encoding/json"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

type whuSessionModel struct {
	UserID     string    `gorm:"column:user_id;primaryKey"`
	Ciphertext []byte    `gorm:"column:ciphertext"`
	DeviceID   string    `gorm:"column:device_id"`
	Scopes     string    `gorm:"column:scopes"`
	IssuedAt   time.Time `gorm:"column:issued_at"`
	ExpiresAt  time.Time `gorm:"column:expires_at"`
	UpdatedAt  time.Time `gorm:"column:updated_at"`
}

func (whuSessionModel) TableName() string { return "openclaw_whu_sessions" }

type tokenEventModel struct {
	ID        int64           `gorm:"column:id;primaryKey"`
	UserID    string          `gorm:"column:user_id"`
	Action    string          `gorm:"column:action"`
	DeviceID  string          `gorm:"column:device_id"`
	Detail    json.RawMessage `gorm:"column:detail;type:jsonb"`
	CreatedAt time.Time       `gorm:"column:created_at"`
}

func (tokenEventModel) TableName() string { return "openclaw_token_events" }

type toolCallModel struct {
	ID         int64           `gorm:"column:id;primaryKey"`
	UserID     string          `gorm:"column:user_id"`
	Tool       string          `gorm:"column:tool"`
	Status     string          `gorm:"column:status"`
	ErrorCode  string          `gorm:"column:error_code"`
	DurationMS int             `gorm:"column:duration_ms"`
	Detail     json.RawMessage `gorm:"column:detail;type:jsonb"`
	CreatedAt  time.Time       `gorm:"column:created_at"`
}

func (toolCallModel) TableName() string { return "openclaw_tool_calls" }

type conversationModel struct {
	ID        string    `gorm:"column:id;primaryKey"`
	UserID    string    `gorm:"column:user_id"`
	Title     string    `gorm:"column:title"`
	CreatedAt time.Time `gorm:"column:created_at"`
	UpdatedAt time.Time `gorm:"column:updated_at"`
}

func (conversationModel) TableName() string { return "openclaw_conversations" }

type messageModel struct {
	ID             string          `gorm:"column:id;primaryKey"`
	ConversationID string          `gorm:"column:conversation_id"`
	Seq            int64           `gorm:"column:seq;->"`
	Role           string          `gorm:"column:role"`
	Content        json.RawMessage `gorm:"column:content;type:jsonb"`
	RunID          string          `gorm:"column:run_id"`
	ToolCallID     string          `gorm:"column:tool_call_id"`
	DispatchedAt   *time.Time      `gorm:"column:dispatched_at"`
	CreatedAt      time.Time       `gorm:"column:created_at"`
}

func (messageModel) TableName() string { return "openclaw_messages" }

type senderLinkModel struct {
	UserID    string     `gorm:"column:user_id;primaryKey"`
	Sender    string     `gorm:"column:sender"`
	Status    string     `gorm:"column:status"`
	LinkedAt  time.Time  `gorm:"column:linked_at"`
	RevokedAt *time.Time `gorm:"column:revoked_at"`
}

func (senderLinkModel) TableName() string { return "openclaw_sender_links" }

// PendingMessage 是待投递给 Gateway 的用户消息（含归属用户）。
type PendingMessage struct {
	Message domain.Message
	UserID  string
}

type Repository struct {
	db *gorm.DB
}

func NewRepository(db *gorm.DB) *Repository {
	return &Repository{db: db}
}

func encodeScopes(scopes []string) string {
	if scopes == nil {
		scopes = []string{}
	}
	data, _ := json.Marshal(scopes)
	return string(data)
}

func decodeScopes(raw string) []string {
	var scopes []string
	if err := json.Unmarshal([]byte(raw), &scopes); err != nil {
		return []string{}
	}
	return scopes
}

func mustJSON(value map[string]any) json.RawMessage {
	if value == nil {
		return json.RawMessage(`{}`)
	}
	data, err := json.Marshal(value)
	if err != nil {
		return json.RawMessage(`{}`)
	}
	return data
}

func (r *Repository) UpsertSession(ctx context.Context, session domain.WhuSession) error {
	model := whuSessionModel{
		UserID:     session.UserID,
		Ciphertext: session.Ciphertext,
		DeviceID:   session.DeviceID,
		Scopes:     encodeScopes(session.Scopes),
		IssuedAt:   session.IssuedAt,
		ExpiresAt:  session.ExpiresAt,
		UpdatedAt:  session.UpdatedAt,
	}
	return r.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "user_id"}},
		DoUpdates: clause.AssignmentColumns([]string{"ciphertext", "device_id", "scopes", "issued_at", "expires_at", "updated_at"}),
	}).Create(&model).Error
}

func (r *Repository) GetSession(ctx context.Context, userID string) (domain.WhuSession, bool, error) {
	var model whuSessionModel
	err := r.db.WithContext(ctx).Where("user_id = ?", userID).Take(&model).Error
	if err == gorm.ErrRecordNotFound {
		return domain.WhuSession{}, false, nil
	}
	if err != nil {
		return domain.WhuSession{}, false, err
	}
	return domain.WhuSession{
		UserID:     model.UserID,
		Ciphertext: model.Ciphertext,
		DeviceID:   model.DeviceID,
		Scopes:     decodeScopes(model.Scopes),
		IssuedAt:   model.IssuedAt,
		ExpiresAt:  model.ExpiresAt,
		UpdatedAt:  model.UpdatedAt,
	}, true, nil
}

func (r *Repository) DeleteSession(ctx context.Context, userID string) (int64, error) {
	result := r.db.WithContext(ctx).Where("user_id = ?", userID).Delete(&whuSessionModel{})
	return result.RowsAffected, result.Error
}

func (r *Repository) InsertTokenEvent(ctx context.Context, userID, action, deviceID string, detail map[string]any) error {
	model := tokenEventModel{
		UserID:    userID,
		Action:    action,
		DeviceID:  deviceID,
		Detail:    mustJSON(detail),
		CreatedAt: time.Now().UTC(),
	}
	return r.db.WithContext(ctx).Create(&model).Error
}

func (r *Repository) InsertToolCall(ctx context.Context, userID, tool, status, errorCode string, durationMS int, detail map[string]any) error {
	model := toolCallModel{
		UserID:     userID,
		Tool:       tool,
		Status:     status,
		ErrorCode:  errorCode,
		DurationMS: durationMS,
		Detail:     mustJSON(detail),
		CreatedAt:  time.Now().UTC(),
	}
	return r.db.WithContext(ctx).Create(&model).Error
}

func (r *Repository) CreateConversation(ctx context.Context, conv domain.Conversation) error {
	model := conversationModel{
		ID:        conv.ID,
		UserID:    conv.UserID,
		Title:     conv.Title,
		CreatedAt: conv.CreatedAt,
		UpdatedAt: conv.UpdatedAt,
	}
	return r.db.WithContext(ctx).Create(&model).Error
}

func (r *Repository) GetConversation(ctx context.Context, userID, id string) (domain.Conversation, bool, error) {
	var model conversationModel
	err := r.db.WithContext(ctx).Where("id = ? AND user_id = ?", id, userID).Take(&model).Error
	if err == gorm.ErrRecordNotFound {
		return domain.Conversation{}, false, nil
	}
	if err != nil {
		return domain.Conversation{}, false, err
	}
	return toConversation(model), true, nil
}

func (r *Repository) GetConversationByID(ctx context.Context, id string) (domain.Conversation, bool, error) {
	var model conversationModel
	err := r.db.WithContext(ctx).Where("id = ?", id).Take(&model).Error
	if err == gorm.ErrRecordNotFound {
		return domain.Conversation{}, false, nil
	}
	if err != nil {
		return domain.Conversation{}, false, err
	}
	return toConversation(model), true, nil
}

func toConversation(model conversationModel) domain.Conversation {
	return domain.Conversation{
		ID: model.ID, UserID: model.UserID, Title: model.Title,
		CreatedAt: model.CreatedAt, UpdatedAt: model.UpdatedAt,
	}
}

func (r *Repository) ListConversations(ctx context.Context, userID string) ([]domain.Conversation, error) {
	var models []conversationModel
	if err := r.db.WithContext(ctx).Where("user_id = ?", userID).Order("updated_at DESC").Find(&models).Error; err != nil {
		return nil, err
	}
	result := make([]domain.Conversation, len(models))
	for i, model := range models {
		result[i] = toConversation(model)
	}
	return result, nil
}

func (r *Repository) DeleteConversation(ctx context.Context, userID, id string) (int64, error) {
	result := r.db.WithContext(ctx).Where("id = ? AND user_id = ?", id, userID).Delete(&conversationModel{})
	return result.RowsAffected, result.Error
}

func (r *Repository) TouchConversation(ctx context.Context, id string, at time.Time, title string) error {
	updates := map[string]any{"updated_at": at}
	if title != "" {
		updates["title"] = title
	}
	return r.db.WithContext(ctx).Model(&conversationModel{}).Where("id = ?", id).Updates(updates).Error
}

func (r *Repository) InsertMessage(ctx context.Context, message domain.Message) (domain.Message, error) {
	content := json.RawMessage(message.Content)
	if len(content) == 0 {
		content = json.RawMessage(`{}`)
	}
	model := messageModel{
		ID:             message.ID,
		ConversationID: message.ConversationID,
		Role:           message.Role,
		Content:        content,
		RunID:          message.RunID,
		ToolCallID:     message.ToolCallID,
		CreatedAt:      message.CreatedAt,
	}
	if err := r.db.WithContext(ctx).Create(&model).Error; err != nil {
		return domain.Message{}, err
	}
	var stored messageModel
	if err := r.db.WithContext(ctx).Where("id = ?", message.ID).Take(&stored).Error; err != nil {
		return domain.Message{}, err
	}
	return toMessage(stored), nil
}

// UpsertToolMessage 以 (conversation_id, tool_call_id) 为键更新或创建工具卡片消息。
func (r *Repository) UpsertToolMessage(ctx context.Context, conversationID, toolCallID, runID string, content []byte, at time.Time) (domain.Message, error) {
	var existing messageModel
	err := r.db.WithContext(ctx).
		Where("conversation_id = ? AND tool_call_id = ? AND tool_call_id <> ''", conversationID, toolCallID).
		Take(&existing).Error
	if err == nil {
		// 推进 seq，让正在监听 SSE 的客户端能收到卡片状态更新。
		updates := map[string]any{
			"content": json.RawMessage(content),
			"run_id":  runID,
			"seq":     gorm.Expr("nextval('openclaw_messages_seq_seq')"),
		}
		if err := r.db.WithContext(ctx).Model(&messageModel{}).
			Where("id = ?", existing.ID).Updates(updates).Error; err != nil {
			return domain.Message{}, err
		}
		var updated messageModel
		if err := r.db.WithContext(ctx).Where("id = ?", existing.ID).Take(&updated).Error; err != nil {
			return domain.Message{}, err
		}
		return toMessage(updated), nil
	}
	if err != gorm.ErrRecordNotFound {
		return domain.Message{}, err
	}
	message := domain.Message{
		ID:             newMessageID(),
		ConversationID: conversationID,
		Role:           domain.RoleTool,
		Content:        string(content),
		RunID:          runID,
		ToolCallID:     toolCallID,
		CreatedAt:      at,
	}
	return r.InsertMessage(ctx, message)
}

func toMessage(model messageModel) domain.Message {
	return domain.Message{
		ID:             model.ID,
		ConversationID: model.ConversationID,
		Seq:            model.Seq,
		Role:           model.Role,
		Content:        string(model.Content),
		RunID:          model.RunID,
		ToolCallID:     model.ToolCallID,
		CreatedAt:      model.CreatedAt,
	}
}

func (r *Repository) ListMessagesAfter(ctx context.Context, conversationID string, afterSeq int64, limit int) ([]domain.Message, error) {
	var models []messageModel
	err := r.db.WithContext(ctx).
		Where("conversation_id = ? AND seq > ?", conversationID, afterSeq).
		Order("seq ASC").Limit(limit).Find(&models).Error
	if err != nil {
		return nil, err
	}
	result := make([]domain.Message, len(models))
	for i, model := range models {
		result[i] = toMessage(model)
	}
	return result, nil
}

func (r *Repository) ListPendingUserMessages(ctx context.Context, limit int) ([]PendingMessage, error) {
	var rows []struct {
		ID             string          `gorm:"column:id"`
		ConversationID string          `gorm:"column:conversation_id"`
		Seq            int64           `gorm:"column:seq"`
		Role           string          `gorm:"column:role"`
		Content        json.RawMessage `gorm:"column:content"`
		RunID          string          `gorm:"column:run_id"`
		ToolCallID     string          `gorm:"column:tool_call_id"`
		CreatedAt      time.Time       `gorm:"column:created_at"`
		UserID         string          `gorm:"column:user_id"`
	}
	err := r.db.WithContext(ctx).
		Table("openclaw_messages AS m").
		Select("m.id, m.conversation_id, m.seq, m.role, m.content, m.run_id, m.tool_call_id, m.created_at, c.user_id AS user_id").
		Joins("JOIN openclaw_conversations AS c ON c.id = m.conversation_id").
		Where("m.dispatched_at IS NULL AND m.role = ?", domain.RoleUser).
		Order("m.seq ASC").Limit(limit).Scan(&rows).Error
	if err != nil {
		return nil, err
	}
	result := make([]PendingMessage, len(rows))
	for i, row := range rows {
		result[i] = PendingMessage{
			Message: domain.Message{
				ID: row.ID, ConversationID: row.ConversationID, Seq: row.Seq,
				Role: row.Role, Content: string(row.Content), RunID: row.RunID,
				ToolCallID: row.ToolCallID, CreatedAt: row.CreatedAt,
			},
			UserID: row.UserID,
		}
	}
	return result, nil
}

func (r *Repository) MarkMessagesDispatched(ctx context.Context, ids []string, at time.Time) error {
	if len(ids) == 0 {
		return nil
	}
	return r.db.WithContext(ctx).Model(&messageModel{}).
		Where("id IN ?", ids).
		Update("dispatched_at", at).Error
}

func (r *Repository) UpsertSenderLink(ctx context.Context, userID string, at time.Time) error {
	model := senderLinkModel{
		UserID:   userID,
		Sender:   domain.SenderFor(userID),
		Status:   domain.LinkStatusLinked,
		LinkedAt: at,
	}
	return r.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "user_id"}},
		DoUpdates: clause.Assignments(map[string]any{"sender": model.Sender, "status": domain.LinkStatusLinked, "linked_at": at, "revoked_at": nil}),
	}).Create(&model).Error
}

func (r *Repository) RevokeSenderLink(ctx context.Context, userID string, at time.Time) error {
	return r.db.WithContext(ctx).Model(&senderLinkModel{}).
		Where("user_id = ?", userID).
		Updates(map[string]any{"status": domain.LinkStatusRevoked, "revoked_at": at}).Error
}

func (r *Repository) SenderLinkStatus(ctx context.Context, userID string) (string, bool, error) {
	var model senderLinkModel
	err := r.db.WithContext(ctx).Where("user_id = ?", userID).Take(&model).Error
	if err == gorm.ErrRecordNotFound {
		return "", false, nil
	}
	if err != nil {
		return "", false, err
	}
	return model.Status, true, nil
}
