import { defineChannelPluginEntry } from "openclaw/plugin-sdk/channel-core";
import { bindingForSession, luotopiaChannelPlugin } from "./channel.js";
import { registerLuotopiaTools } from "./tools.js";
export default defineChannelPluginEntry({
    id: "luotopia",
    name: "Luotopia",
    description: "Luotopia App 渠道与校园工具。",
    plugin: luotopiaChannelPlugin,
    registerFull(api) {
        const streamState = new Map();
        const agentEvents = api.agent?.events;
        agentEvents?.registerAgentEventSubscription?.({
            id: "luotopia-tool-events",
            description: "把 agent 工具事件回传为 Luotopia 会话中的工具卡片",
            streams: ["tool", "assistant"],
            handle: async (event) => {
                const binding = bindingForSession(event?.sessionKey);
                if (!binding) {
                    return;
                }
                const data = event.data ?? {};
                if (event.stream === "assistant") {
                    const rawText = typeof data.text === "string" ? data.text : "";
                    const rawDelta = typeof data.delta === "string" ? data.delta : "";
                    const itemId = typeof data.itemId === "string" ? data.itemId : "";
                    const runId = event.runId ?? "";
                    const sessionKey = event.sessionKey ?? "";
                    const previous = streamState.get(sessionKey);
                    const startedNew = previous === undefined ||
                        previous.runId !== runId ||
                        (itemId !== "" && previous.itemId !== "" && itemId !== previous.itemId);
                    if (startedNew) {
                        streamState.set(sessionKey, { runId, itemId });
                    }
                    // OpenClaw 的 replace 事件携带 text 全量快照；只清空会把正文丢掉。
                    let reset = data.replace === true || startedNew;
                    let delta = rawDelta;
                    if (reset) {
                        delta = rawText || rawDelta;
                    }
                    else if (delta === "" && rawText !== "") {
                        reset = true;
                        delta = rawText;
                    }
                    if (!reset && delta === "") {
                        return;
                    }
                    try {
                        await binding.client.sendReply({
                            conversationId: binding.conversationId,
                            runId,
                            delta,
                            reset,
                            final: false,
                        });
                    }
                    catch {
                        // 流式增量丢失可由最终消息兜底。
                    }
                    return;
                }
                const phase = String(data.phase ?? "");
                if (phase !== "start" && phase !== "result") {
                    return;
                }
                const toolCallId = String(data.toolCallId ?? "");
                if (!toolCallId) {
                    return;
                }
                try {
                    await binding.client.sendToolEvent({
                        conversationId: binding.conversationId,
                        runId: event.runId ?? "",
                        toolCallId,
                        name: String(data.name ?? ""),
                        phase: phase,
                        isError: Boolean(data.isError),
                    });
                }
                catch {
                    // 工具卡片回传失败不影响主流程。
                }
            },
        });
        registerLuotopiaTools(api);
    },
});
