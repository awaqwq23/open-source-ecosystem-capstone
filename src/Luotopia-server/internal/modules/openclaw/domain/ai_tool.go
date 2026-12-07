package domain

const (
	AppToolSourceNative = "native"
	AppToolSourcePlugin = "plugin"
)

// AppToolDescriptor 是 App 内模块或插件注册的 AI 原生接口描述。
type AppToolDescriptor struct {
	Name        string         `json:"name"`
	Title       string         `json:"title,omitempty"`
	Description string         `json:"description"`
	Module      string         `json:"module,omitempty"`
	Source      string         `json:"source"`
	PluginID    string         `json:"plugin_id,omitempty"`
	ReadOnly    bool           `json:"read_only"`
	InputSchema map[string]any `json:"input_schema,omitempty"`
	TimeoutMS   int            `json:"timeout_ms,omitempty"`
}
