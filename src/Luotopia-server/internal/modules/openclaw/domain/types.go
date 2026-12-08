package domain

import "time"

// WhuSession 是托管在服务端的 WHU CAS 会话（单值）。
type WhuSession struct {
	UserID     string
	Ciphertext []byte
	DeviceID   string
	Scopes     []string
	IssuedAt   time.Time
	ExpiresAt  time.Time
	UpdatedAt  time.Time
}

// Authorization 是对外展示的授权状态。
type Authorization struct {
	Authorized bool      `json:"authorized"`
	DeviceID   string    `json:"device_id"`
	Scopes     []string  `json:"scopes"`
	UpdatedAt  time.Time `json:"updated_at"`
	ExpiresAt  time.Time `json:"expires_at"`
}

// Conversation 是一次 OpenClaw 会话。
type Conversation struct {
	ID        string    `json:"id"`
	UserID    string    `json:"user_id"`
	Title     string    `json:"title"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

// MessageContent 是消息正文的 JSON 结构。
type MessageContent struct {
	Text    string `json:"text,omitempty"`
	Name    string `json:"name,omitempty"`
	Phase   string `json:"phase,omitempty"`
	IsError bool   `json:"is_error,omitempty"`
	Kind    string `json:"kind,omitempty"`
	Args    string `json:"args,omitempty"`
	Result  string `json:"result,omitempty"`
}

// Message 是会话中的一条消息；role 取 user / assistant / tool。
type Message struct {
	ID             string    `json:"id"`
	ConversationID string    `json:"conversation_id"`
	Seq            int64     `json:"seq"`
	Role           string    `json:"role"`
	Content        string    `json:"content"`
	RunID          string    `json:"run_id,omitempty"`
	ToolCallID     string    `json:"tool_call_id,omitempty"`
	CreatedAt      time.Time `json:"created_at"`
}

// MessageView 是返回给客户端的消息投影。
type MessageView struct {
	ID      string `json:"id"`
	Seq     int64  `json:"seq"`
	Role    string `json:"role"`
	Content any    `json:"content"`
	RunID   string `json:"run_id,omitempty"`
	CreatedAt time.Time `json:"created_at"`
}

const (
	RoleUser      = "user"
	RoleAssistant = "assistant"
	RoleTool      = "tool"

	LinkStatusLinked  = "linked"
	LinkStatusRevoked = "revoked"

	TokenActionGrant  = "grant"
	TokenActionRevoke = "revoke"
	TokenActionExpire = "expire"
)

// SenderFor 返回 Gateway 侧的稳定 sender 标识。
func SenderFor(userID string) string {
	return "luotopia:" + userID
}
