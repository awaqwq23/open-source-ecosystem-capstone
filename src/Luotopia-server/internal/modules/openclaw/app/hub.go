package app

import "sync"

// DeltaHub 保存正在流式输出的助手文本（内存级，不落库）。
// 单实例部署下足够；进程重启后未完成增量丢失，最终文本仍会落库。
type DeltaHub struct {
	mu       sync.Mutex
	buffers  map[string]string
	closed   map[string]bool
	watchers map[string]map[chan struct{}]struct{}
}

func NewDeltaHub() *DeltaHub {
	return &DeltaHub{
		buffers:  make(map[string]string),
		closed:   make(map[string]bool),
		watchers: make(map[string]map[chan struct{}]struct{}),
	}
}

func (h *DeltaHub) Append(conversationID, text string) {
	if text == "" {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	// 最终回复落库后到达的迟到增量直接丢弃，避免回复结束后再冒出流式气泡。
	if h.closed[conversationID] {
		return
	}
	h.buffers[conversationID] += text
	h.notifyLocked(conversationID)
}

func (h *DeltaHub) Peek(conversationID string) string {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.buffers[conversationID]
}

// Reset 清空增量并重新允许后续增量（对应上游 replace 语义或新 run 开始）。
func (h *DeltaHub) Reset(conversationID string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.buffers, conversationID)
	delete(h.closed, conversationID)
	h.notifyLocked(conversationID)
}

// Close 清空增量并拒绝迟到增量（最终回复已落库）。
func (h *DeltaHub) Close(conversationID string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.buffers, conversationID)
	h.closed[conversationID] = true
	h.notifyLocked(conversationID)
}

// Subscribe 返回增量变更信号；收到信号后调用方应 Peek 读取当前完整文本。
func (h *DeltaHub) Subscribe(conversationID string) (<-chan struct{}, func()) {
	ch := make(chan struct{}, 1)
	h.mu.Lock()
	if h.watchers[conversationID] == nil {
		h.watchers[conversationID] = make(map[chan struct{}]struct{})
	}
	h.watchers[conversationID][ch] = struct{}{}
	h.mu.Unlock()
	return ch, func() {
		h.mu.Lock()
		defer h.mu.Unlock()
		delete(h.watchers[conversationID], ch)
		if len(h.watchers[conversationID]) == 0 {
			delete(h.watchers, conversationID)
		}
	}
}

func (h *DeltaHub) notifyLocked(conversationID string) {
	for ch := range h.watchers[conversationID] {
		select {
		case ch <- struct{}{}:
		default:
		}
	}
}
