import { defineChannelPluginEntry } from "openclaw/plugin-sdk/channel-core";
import { bindingForSession, luotopiaChannelPlugin } from "./channel.js";
import { registerLuotopiaTools } from "./tools.js";
export default defineChannelPluginEntry({
    id: "luotopia",
    name: "Luotopia",
    description: "Luotopia App 渠道与校园工具。",
    plugin: luotopiaChannelPlugin,
    registerFull(api) {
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
                    const delta = typeof data.delta === "string" ? data.delta : "";
                    const replace = data.replace === true;
                    if (!delta && !replace) {
                        return;
                    }
                    try {
                        await binding.client.sendReply({
                            conversationId: binding.conversationId,
                            runId: event.runId ?? "",
                            delta,
                            reset: replace,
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
