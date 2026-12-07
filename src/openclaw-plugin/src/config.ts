import type { OpenClawConfig } from "openclaw/plugin-sdk/channel-core";

export const DEFAULT_ACCOUNT_ID = "default";

export type LuotopiaChannelConfig = {
  enabled?: boolean;
  baseUrl?: string;
  channelToken?: string;
  serviceToken?: string;
  agentId?: string;
  allowWhuHttp?: boolean;
  allowWrites?: boolean;
};

export type ResolvedLuotopiaAccount = {
  accountId: string;
  enabled: boolean;
  configured: boolean;
  config: LuotopiaChannelConfig;
};

export function resolveLuotopiaAccount(params: {
  cfg: OpenClawConfig;
  accountId?: string | null;
}): ResolvedLuotopiaAccount {
  const channels = params.cfg.channels as
    | Record<string, LuotopiaChannelConfig | undefined>
    | undefined;
  const config = channels?.luotopia ?? {};
  return {
    accountId: params.accountId ?? DEFAULT_ACCOUNT_ID,
    enabled: config.enabled !== false,
    configured: Boolean(config.baseUrl && config.channelToken),
    config,
  };
}

export function listLuotopiaAccountIds(_cfg: OpenClawConfig): string[] {
  return [DEFAULT_ACCOUNT_ID];
}

export function resolveBaseUrl(config: LuotopiaChannelConfig): string {
  return (config.baseUrl ?? "").replace(/\/+$/, "");
}
