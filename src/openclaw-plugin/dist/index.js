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
            streams: ["tool"],
            handle: async (event) => {
                const binding = bindingForSession(event?.sessionKey);
                if (!binding) {
                    return;
                }
                const data = event.data ?? {};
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
