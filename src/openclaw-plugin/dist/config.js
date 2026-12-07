export const DEFAULT_ACCOUNT_ID = "default";
export function resolveLuotopiaAccount(params) {
    const channels = params.cfg.channels;
    const config = channels?.luotopia ?? {};
    return {
        accountId: params.accountId ?? DEFAULT_ACCOUNT_ID,
        enabled: config.enabled !== false,
        configured: Boolean(config.baseUrl && config.channelToken),
        config,
    };
}
export function listLuotopiaAccountIds(_cfg) {
    return [DEFAULT_ACCOUNT_ID];
}
export function resolveBaseUrl(config) {
    return (config.baseUrl ?? "").replace(/\/+$/, "");
}
