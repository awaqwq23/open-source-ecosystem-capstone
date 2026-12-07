package app

import "sync"

// DeltaHub 保存正在流式输出的助手文本（内存级，不落库）。
// 单实例部署下足够；进程重启后未完成增量丢失，最终文本仍会落库。
type DeltaHub struct {
	mu      sync.Mutex
	buffers map[string]string
}

func NewDeltaHub() *DeltaHub {
	return &DeltaHub{buffers: make(map[string]string)}
}

func (h *DeltaHub) Append(conversationID, text string) {
	if text == "" {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	h.buffers[conversationID] += text
}

func (h *DeltaHub) Peek(conversationID string) string {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.buffers[conversationID]
}

func (h *DeltaHub) Clear(conversationID string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.buffers, conversationID)
}
