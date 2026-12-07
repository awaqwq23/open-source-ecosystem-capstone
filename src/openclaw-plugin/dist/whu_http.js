import { Type } from "typebox";
import { resolveLuotopiaAccount } from "./config.js";
const ALLOWED_SUFFIXES = [".whu.edu.cn"];
const MAX_RESPONSE_BYTES = 1024 * 1024;
function isPrivateHost(hostname) {
    const host = hostname.toLowerCase();
    if (host === "localhost" || host.endsWith(".local") || host.endsWith(".internal")) {
        return true;
    }
    return /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host === "::1" || host.startsWith("[");
}
function hostAllowed(rawUrl) {
    let parsed;
    try {
        parsed = new URL(rawUrl);
    }
    catch {
        return false;
    }
    if (parsed.protocol !== "https:") {
        return false;
    }
    if (isPrivateHost(parsed.hostname)) {
        return false;
    }
    const host = parsed.hostname.toLowerCase();
    return ALLOWED_SUFFIXES.some((suffix) => host === suffix.slice(1) || host.endsWith(suffix));
}
function resolveSender(ctx) {
    const record = ctx;
    const candidates = [
        record?.requester?.sender,
        record?.sender,
        record?.requesterSenderId,
    ];
    for (const candidate of candidates) {
        if (typeof candidate === "string" && candidate.startsWith("luotopia:")) {
            return candidate;
        }
    }
    return undefined;
}
export function registerWhuHttpTool(api, client) {
    const account = resolveLuotopiaAccount({ cfg: api.config, accountId: null });
    if (!account.config.allowWhuHttp || !account.config.serviceToken) {
        return;
    }
    api.registerTool((ctx) => {
        const sender = resolveSender(ctx);
        if (!sender) {
            return null;
        }
        const userId = sender.slice("luotopia:".length);
        return {
            name: "whu_http",
            label: "WHU HTTP",
            description: "以当前用户的武大 CAS 会话访问白名单内的武大系统接口。仅支持只读 GET；写操作默认拒绝。",
            parameters: Type.Object({
                method: Type.Union([Type.Literal("GET"), Type.Literal("POST")]),
                url: Type.String(),
                headers: Type.Optional(Type.Record(Type.String(), Type.String())),
                body: Type.Optional(Type.String()),
                purpose: Type.String(),
            }),
            resultContentSource: "network",
            async execute(_toolCallId, params) {
                const fail = (message) => ({
                    content: [{ type: "text", text: `工具错误：${message}` }],
                    details: { isError: true },
                });
                if (!hostAllowed(params.url)) {
                    return fail("URL 不在武大域名白名单内或属于私网地址。");
                }
                if (params.method !== "GET") {
                    return fail("写操作未启用审批通道，当前仅支持只读 GET。");
                }
                const session = await client.fetchWhuSession(userId);
                if (!session?.cas_cookie) {
                    return fail("需要先在 Luotopia App 内登录武大并授权 OpenClaw。");
                }
                const headers = {
                    Cookie: session.cas_cookie,
                    ...(params.headers ?? {}),
                };
                const response = await fetch(params.url, {
                    method: "GET",
                    headers,
                    signal: AbortSignal.timeout(15_000),
                });
                const text = (await response.text()).slice(0, MAX_RESPONSE_BYTES);
                return {
                    content: [{ type: "text", text: text || "(空响应)" }],
                    details: { status: response.status, isError: !response.ok },
                };
            },
        };
    }, { name: "whu_http", workspaceAccess: false });
}
