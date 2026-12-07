import {
  createChannelPluginBase,
  createChatChannelPlugin,
  type OpenClawConfig,
} from "openclaw/plugin-sdk/channel-core";
import { createChannelInboundEnvelopeBuilderAsync } from "openclaw/plugin-sdk/channel-inbound";
import { resolveAgentRoute } from "openclaw/plugin-sdk/routing";

import { LuotopiaClient, type LuotopiaInboundMessage, type LogFn } from "./client.js";
import {
  DEFAULT_ACCOUNT_ID,
  listLuotopiaAccountIds,
  resolveLuotopiaAccount,
  resolveBaseUrl,
  type ResolvedLuotopiaAccount,
} from "./config.js";

export type ConversationBinding = {
  conversationId: string;
  client: LuotopiaClient;
};

const sessionBindings = new Map<string, ConversationBinding>();
const toolHintCache = new Map<string, { text: string; at: number }>();
const TOOL_HINT_TTL_MS = 60_000;

async function appToolHint(client: LuotopiaClient, userId: string): Promise<string> {
  const cached = toolHintCache.get(userId);
  const now = Date.now();
  if (cached && now - cached.at < TOOL_HINT_TTL_MS) {
    return cached.text;
  }
  let text = "";
  try {
    const tools = await client.listAppTools(userId);
    if (tools.length > 0) {
      const names = tools
        .slice(0, 40)
        .map((tool) => (tool.title ? `${tool.name}（${tool.title}）` : tool.name))
        .join("、");
      text =
        `【App 工具】可调用 luotopia_app_tools 查看完整目录与参数 schema，` +
        `再用 luotopia_app_call 传入 tool 与 arguments 调用。当前可用：${names}`;
      if (text.length > 600) {
        text = `${text.slice(0, 597)}...`;
      }
    }
  } catch {
    text = "";
  }
  toolHintCache.set(userId, { text, at: now });
  return text;
}

export function bindingForSession(sessionKey?: string): ConversationBinding | undefined {
  if (!sessionKey) {
    return undefined;
  }
  return sessionBindings.get(sessionKey);
}

function registerSessionBinding(sessionKey: string, binding: ConversationBinding): void {
  sessionBindings.set(sessionKey, binding);
}

// channelRuntime 的内部结构随 Gateway 版本演进，公开 SDK 只保证 ChannelRuntimeSurface，
// 这里按官方内置 channel（a2a）的调用形态使用，并在缺失时显式报错。
type InboundRuntime = {
  ingress?: { resolveStable?: (params: Record<string, unknown>) => Promise<any> };
  buildContext?: (params: Record<string, unknown>) => unknown;
  dispatch?: (params: Record<string, unknown>) => Promise<any>;
};

type ChannelRuntimeLike = { inbound?: InboundRuntime };

const accountConfigAdapter = {
  listAccountIds: listLuotopiaAccountIds,
  resolveAccount: (cfg: OpenClawConfig, accountId?: string | null) =>
    resolveLuotopiaAccount({ cfg, accountId }),
  defaultAccountId: () => DEFAULT_ACCOUNT_ID,
  isEnabled: (account: ResolvedLuotopiaAccount) => account.enabled,
  isConfigured: (account: ResolvedLuotopiaAccount) => account.configured,
  describeAccount: (account: ResolvedLuotopiaAccount) => ({
    accountId: account.accountId,
    enabled: account.enabled,
    configured: account.configured,
  }),
};

const base = createChannelPluginBase<ResolvedLuotopiaAccount>({
  id: "luotopia",
  meta: {
    id: "luotopia",
    label: "Luotopia",
  },
  config: accountConfigAdapter,
});

export const luotopiaChannelPlugin = createChatChannelPlugin<ResolvedLuotopiaAccount>({
  base: {
    ...base,
    config: accountConfigAdapter,
    capabilities: { chatTypes: ["direct"] },
    gateway: {
      startAccount: async (ctx) => {
        const account = ctx.account;
        if (!account.configured) {
          throw new Error("Luotopia channel 未配置 baseUrl/channelToken");
        }
        const runtime = (ctx as unknown as { channelRuntime?: ChannelRuntimeLike }).channelRuntime;
        const inbound = runtime?.inbound;
        if (!inbound?.dispatch || !inbound.buildContext) {
          throw new Error(
            "Gateway 未提供 channelRuntime.inbound；请使用支持外部 channel 的 OpenClaw 版本并重启 Gateway",
          );
        }
        const client = new LuotopiaClient({
          baseUrl: resolveBaseUrl(account.config),
          channelToken: account.config.channelToken ?? "",
          serviceToken: account.config.serviceToken ?? "",
        });
        const log: LogFn = (message) => ctx.log?.info?.(message);
        ctx.setStatus({
          accountId: ctx.accountId,
          running: true,
          lifecycle: "starting",
          configured: true,
          enabled: true,
        } as never);
        try {
          await client.run(
            async (message) => {
              await dispatchInbound({
                cfg: ctx.cfg,
                accountId: ctx.accountId,
                inbound,
                client,
                message,
                log,
              });
            },
            ctx.abortSignal,
            log,
          );
        } finally {
          ctx.setStatus({
            accountId: ctx.accountId,
            running: false,
            lifecycle: "stopped",
            configured: true,
            enabled: true,
          } as never);
        }
      },
    },
  },
});

async function dispatchInbound(params: {
  cfg: OpenClawConfig;
  accountId: string;
  inbound: InboundRuntime;
  client: LuotopiaClient;
  message: LuotopiaInboundMessage;
  log: LogFn;
}): Promise<void> {
  const { cfg, accountId, inbound, client, message, log } = params;
  const peerId = `${message.sender}|${message.conversationId}`;
  const route = resolveAgentRoute({
    cfg,
    channel: "luotopia",
    accountId,
    peer: { kind: "direct", id: peerId },
    dmScope: "per-account-channel-peer",
  });

  let ingress: unknown;
  if (inbound.ingress?.resolveStable) {
    ingress = await inbound.ingress.resolveStable({
      channelId: "luotopia",
      accountId,
      cfg,
      identity: { key: "sender", entryIdPrefix: "luotopia-entry" },
      subject: { stableId: message.sender },
      conversation: { kind: "direct", id: message.conversationId },
      contextBinding: {
        agentId: route.agentId,
        sessionKey: route.sessionKey,
        messageId: message.messageId,
        inboundEventKind: "user_request",
      },
      dmPolicy: "allowlist",
      allowFrom: [message.sender],
    });
    const admission = (ingress as { ingress?: { admission?: string } } | undefined)?.ingress
      ?.admission;
    if (admission && admission !== "dispatch") {
      await client.sendReply({
        conversationId: message.conversationId,
        text: "该用户未被允许使用 Luotopia 通道。",
        final: true,
      });
      return;
    }
  }

  const envelopeBuilder = await (
    createChannelInboundEnvelopeBuilderAsync as unknown as (params: {
      cfg: OpenClawConfig;
      route: unknown;
    }) => Promise<
      (envelope: {
        channel: string;
        from: string;
        timestamp: number;
        body: string;
      }) => unknown
    >
  )({ cfg, route });
  const timestamp = Date.now();
  const toolHint = await appToolHint(client, message.userId);
  const bodyForAgent = toolHint ? `${toolHint}\n\n${message.text}` : message.text;
  const envelope = envelopeBuilder({
    channel: "Luotopia",
    from: message.sender,
    timestamp,
    body: message.text,
  });

  const ctxPayload = inbound.buildContext?.({
    channel: "luotopia",
    accountId,
    messageId: message.messageId,
    messageIdFull: message.messageId,
    timestamp,
    from: message.sender,
    sender: { id: message.sender, name: message.sender },
    conversation: { kind: "direct", id: message.conversationId, label: message.sender },
    route: {
      agentId: route.agentId,
      dmScope: route.dmScope,
      accountId: route.accountId,
      routeSessionKey: route.sessionKey,
      dispatchSessionKey: route.sessionKey,
    },
    reply: { to: message.sender, originatingTo: message.sender },
    message: {
      body: envelope,
      bodyForAgent,
      rawBody: message.text,
      commandBody: message.text,
    },
    channelIngress: ingress,
    extra: { CommandInterpretationSuppressed: true },
  });

  registerSessionBinding(route.sessionKey, {
    conversationId: message.conversationId,
    client,
  });

  try {
    const result = await inbound.dispatch?.({
      cfg,
      channel: "luotopia",
      accountId,
      route: {
        agentId: route.agentId,
        dmScope: route.dmScope,
        sessionKey: route.sessionKey,
      },
      ctxPayload,
      delivery: {
        deliver: async (payload: { text?: string }, meta: { kind?: string }) => {
          if (meta?.kind !== "final") {
            return;
          }
          const text = (payload?.text ?? "").trim();
          if (text) {
            await client.sendReply({
              conversationId: message.conversationId,
              text,
              final: true,
            });
          }
        },
        onError: (error: unknown) => {
          log(`agent 运行失败：${String(error)}`);
        },
      },
      replyOptions: { sourceReplyDeliveryMode: "automatic" },
      replyPipeline: {},
    });
    const admission = result?.admission?.kind;
    if (admission && admission !== "dispatch") {
      await client.sendReply({
        conversationId: message.conversationId,
        text: `消息未被处理：${String(admission)}`,
        final: true,
      });
    }
  } catch (error) {
    log(`投递消息失败：${String(error)}`);
    try {
      await client.sendReply({
        conversationId: message.conversationId,
        text: "OpenClaw 处理消息失败，请稍后重试。",
        final: true,
      });
    } catch {
      // 回传失败时保持静默，等待重连。
    }
  }
}
