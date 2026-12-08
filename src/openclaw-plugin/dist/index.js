import { defineChannelPluginEntry } from "openclaw/plugin-sdk/channel-core";
function stringifyEventValue(value) {
    if (value === undefined || value === null) {
        return "";
    }
    try {
        const text = typeof value === "string" ? value : JSON.stringify(value);
        return text.length > 4000 ? `${text.slice(0, 4000)}…` : text;
    }
    catch {
        return "";
    }
}
import { bindingForSession, luotopiaChannelPlugin } from "./channel.js";
import { registerLuotopiaTools } from "./tools.js";
export default defineChannelPluginEntry({
    id: "luotopia",
    name: "Luotopia",
    description: "Luotopia App 渠道与校园工具。",
    plugin: luotopiaChannelPlugin,
    registerFull(api) {
        const streamState = new Map();
        const runSessions = new Map();
        const agentEvents = api.agent?.events;
        agentEvents?.registerAgentEventSubscription?.({
            id: "luotopia-tool-events",
            description: "把 agent 工具事件回传为 Luotopia 会话中的工具卡片",
            streams: ["tool", "assistant", "lifecycle"],
            handle: async (event) => {
                const runId = event?.runId ?? "";
                const explicitSessionKey = typeof event?.sessionKey === "string" ? event.sessionKey : "";
                // assistant/tool 事件不携带 sessionKey，用 lifecycle 事件建立 runId 映射。
                if (event?.stream === "lifecycle") {
                    if (runId && explicitSessionKey) {
                        if (runSessions.size >= 512 && !runSessions.has(runId)) {
                            const oldest = runSessions.keys().next().value;
                            if (oldest !== undefined) {
                                runSessions.delete(oldest);
                            }
                        }
                        runSessions.set(runId, explicitSessionKey);
                    }
                    return;
                }
                const sessionKey = explicitSessionKey || runSessions.get(runId) || "";
                const binding = bindingForSession(sessionKey);
                if (!binding) {
                    return;
                }
                const data = event.data ?? {};
                if (event.stream === "assistant") {
                    const rawText = typeof data.text === "string" ? data.text : "";
                    const rawDelta = typeof data.delta === "string" ? data.delta : "";
                    const itemId = typeof data.itemId === "string" ? data.itemId : "";
                    const previous = streamState.get(sessionKey);
                    const startedNew = previous === undefined ||
                        previous.runId !== runId ||
                        (itemId !== "" && previous.itemId !== "" && itemId !== previous.itemId);
                    if (startedNew) {
                        if (previous) {
                            try {
                                await binding.client.sendCommentary({
                                    conversationId: binding.conversationId,
                                    runId: previous.runId || runId,
                                });
                            }
                            catch {
                                // 旁白回传失败不影响流式正文。
                            }
                        }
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
                if (phase === "start") {
                    try {
                        await binding.client.sendCommentary({
                            conversationId: binding.conversationId,
                            runId: event.runId ?? "",
                        });
                    }
                    catch {
                        // 旁白回传失败不影响工具卡片。
                    }
                }
                try {
                    await binding.client.sendToolEvent({
                        conversationId: binding.conversationId,
                        runId: event.runId ?? "",
                        toolCallId,
                        name: String(data.name ?? ""),
                        phase: phase,
                        args: stringifyEventValue(data.args),
                        result: stringifyEventValue(data.result),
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
