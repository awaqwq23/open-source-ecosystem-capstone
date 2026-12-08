export type LuotopiaInboundMessage = {
  type: "message";
  conversationId: string;
  messageId: string;
  userId: string;
  sender: string;
  text: string;
  createdAt?: string;
};

export type LogFn = (message: string) => void;

export type AppToolDescriptor = {
  name: string;
  title?: string;
  description: string;
  module?: string;
  source: "native" | "plugin";
  plugin_id?: string;
  read_only: boolean;
  input_schema?: Record<string, unknown>;
  timeout_ms?: number;
};

export type AppToolCallResult = {
  isError?: boolean;
  content?: unknown;
  error?: { code?: string; message?: string };
};

export type LuotopiaClientOptions = {
  baseUrl: string;
  channelToken: string;
  serviceToken?: string;
};

const RECONNECT_DELAYS_MS = [1000, 2000, 5000, 10000, 30000];

export class LuotopiaClient {
  private readonly baseUrl: string;
  private readonly channelToken: string;
  private readonly serviceToken: string;
  private channelQueue: Promise<void> = Promise.resolve();

  constructor(options: LuotopiaClientOptions) {
    this.baseUrl = options.baseUrl.replace(/\/+$/, "");
    this.channelToken = options.channelToken;
    this.serviceToken = options.serviceToken ?? "";
  }

  private endpoint(path: string): string {
    return `${this.baseUrl}/api/v1/openclaw${path}`;
  }

  async run(
    onMessage: (message: LuotopiaInboundMessage) => Promise<void> | void,
    signal: AbortSignal,
    log?: LogFn,
  ): Promise<void> {
    let attempt = 0;
    while (!signal.aborted) {
      try {
        await this.streamOnce(onMessage, signal);
        attempt = 0;
      } catch (error) {
        if (signal.aborted) {
          return;
        }
        const delay = RECONNECT_DELAYS_MS[Math.min(attempt, RECONNECT_DELAYS_MS.length - 1)];
        attempt += 1;
        log?.(`Luotopia channel 连接中断：${describeError(error)}，${delay}ms 后重连`);
        await sleep(delay, signal);
      }
    }
  }

  private async streamOnce(
    onMessage: (message: LuotopiaInboundMessage) => Promise<void> | void,
    signal: AbortSignal,
  ): Promise<void> {
    const response = await fetch(this.endpoint("/channel/stream"), {
      headers: {
        Authorization: `Bearer ${this.channelToken}`,
        Accept: "text/event-stream",
      },
      signal,
    });
    if (!response.ok || !response.body) {
      throw new Error(`channel stream HTTP ${response.status}`);
    }
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";
    for (;;) {
      const { value, done } = await reader.read();
      if (done) {
        return;
      }
      buffer += decoder.decode(value, { stream: true });
      let boundary = buffer.indexOf("\n\n");
      while (boundary >= 0) {
        const chunk = buffer.slice(0, boundary);
        buffer = buffer.slice(boundary + 2);
        await this.handleChunk(chunk, onMessage);
        boundary = buffer.indexOf("\n\n");
      }
    }
  }

  private async handleChunk(
    chunk: string,
    onMessage: (message: LuotopiaInboundMessage) => Promise<void> | void,
  ): Promise<void> {
    let event = "message";
    const dataLines: string[] = [];
    for (const line of chunk.split("\n")) {
      if (line.startsWith("event:")) {
        event = line.slice("event:".length).trim();
      } else if (line.startsWith("data:")) {
        dataLines.push(line.slice("data:".length).trim());
      }
    }
    if (event !== "message" || dataLines.length === 0) {
      return;
    }
    let parsed: unknown;
    try {
      parsed = JSON.parse(dataLines.join("\n"));
    } catch {
      return;
    }
    const message = parsed as LuotopiaInboundMessage;
    if (message && message.type === "message" && message.conversationId && message.text) {
      await onMessage(message);
    }
  }

  async sendReply(params: {
    conversationId: string;
    runId?: string;
    text?: string;
    delta?: string;
    reset?: boolean;
    final?: boolean;
  }): Promise<void> {
    await this.enqueueChannel({
      type: "reply",
      conversationId: params.conversationId,
      runId: params.runId ?? "",
      text: params.text ?? "",
      delta: params.delta ?? "",
      reset: params.reset ?? false,
      final: params.final ?? false,
    });
  }

  async sendCommentary(params: {
    conversationId: string;
    runId?: string;
  }): Promise<void> {
    await this.enqueueChannel({
      type: "commentary",
      conversationId: params.conversationId,
      runId: params.runId ?? "",
    });
  }

  async sendToolEvent(params: {
    conversationId: string;
    runId?: string;
    toolCallId: string;
    name: string;
    phase: "start" | "result";
    args?: string;
    result?: string;
    isError?: boolean;
  }): Promise<void> {
    await this.enqueueChannel({
      type: "tool",
      conversationId: params.conversationId,
      runId: params.runId ?? "",
      toolCallId: params.toolCallId,
      name: params.name,
      phase: params.phase,
      args: params.args ?? "",
      result: params.result ?? "",
      isError: params.isError ?? false,
    });
  }

  // agent 事件是并发投递的；按调用顺序串行回传，避免增量乱序拼接。
  private enqueueChannel(body: Record<string, unknown>): Promise<void> {
    const next = this.channelQueue.then(
      () => this.postChannel(body),
      () => this.postChannel(body),
    );
    this.channelQueue = next.catch(() => {});
    return next;
  }

  private async postChannel(body: Record<string, unknown>): Promise<void> {
    const response = await fetch(this.endpoint("/channel/messages"), {
      method: "POST",
      headers: {
        Authorization: `Bearer ${this.channelToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) {
      throw new Error(`channel messages HTTP ${response.status}`);
    }
  }

  async callTool(
    tool: string,
    userId: string,
    params: Record<string, unknown>,
  ): Promise<{ isError?: boolean; content?: unknown; error?: unknown }> {
    const response = await fetch(
      `${this.baseUrl}/internal/openclaw/tools/${encodeURIComponent(tool)}`,
      {
        method: "POST",
        headers: {
          "X-Service-Token": this.serviceToken,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ user_id: userId, params }),
      },
    );
    if (!response.ok) {
      return {
        isError: true,
        error: { code: `http_${response.status}`, message: await safeText(response) },
      };
    }
    return (await response.json()) as { isError?: boolean; content?: unknown; error?: unknown };
  }

  async listAppTools(userId: string): Promise<AppToolDescriptor[]> {
    const response = await fetch(
      `${this.baseUrl}/internal/openclaw/app-tools/catalog?user_id=${encodeURIComponent(userId)}`,
      { headers: { "X-Service-Token": this.serviceToken } },
    );
    if (!response.ok) {
      return [];
    }
    const payload = (await response.json()) as { tools?: AppToolDescriptor[] };
    return Array.isArray(payload.tools) ? payload.tools : [];
  }

  async callAppTool(
    userId: string,
    tool: string,
    args: Record<string, unknown>,
  ): Promise<AppToolCallResult> {
    const response = await fetch(`${this.baseUrl}/internal/openclaw/app-tools/call`, {
      method: "POST",
      headers: {
        "X-Service-Token": this.serviceToken,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ user_id: userId, tool, arguments: args }),
    });
    if (!response.ok) {
      return {
        isError: true,
        error: { code: `http_${response.status}`, message: await safeText(response) },
      };
    }
    return (await response.json()) as AppToolCallResult;
  }

  async fetchWhuSession(userId: string): Promise<{
    user_id: string;
    cas_cookie: string;
    education_cookie?: string;
    scopes?: string[];
    expires_at?: string;
  } | null> {
    const response = await fetch(
      `${this.baseUrl}/internal/openclaw/whu-session?user_id=${encodeURIComponent(userId)}`,
      { headers: { "X-Service-Token": this.serviceToken } },
    );
    if (!response.ok) {
      return null;
    }
    return (await response.json()) as {
      user_id: string;
      cas_cookie: string;
      education_cookie?: string;
      scopes?: string[];
      expires_at?: string;
    };
  }
}

function sleep(ms: number, signal: AbortSignal): Promise<void> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      signal.removeEventListener("abort", onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(timer);
      resolve();
    };
    signal.addEventListener("abort", onAbort, { once: true });
  });
}

function describeError(error: unknown): string {
  if (error instanceof Error) {
    return error.message;
  }
  return String(error);
}

async function safeText(response: Response): Promise<string> {
  try {
    return (await response.text()).slice(0, 500);
  } catch {
    return "";
  }
}
