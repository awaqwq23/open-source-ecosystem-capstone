import { Type } from "typebox";
import { LuotopiaClient } from "./client.js";
import { resolveBaseUrl, resolveLuotopiaAccount } from "./config.js";
import { registerWhuHttpTool } from "./whu_http.js";
const TOOLS = [
    {
        name: "luotopia_weather_current",
        label: "校园天气",
        description: "查询武汉大学校园天气（只读）。",
        parameters: Type.Object({}),
        forward: "weather_current",
    },
    {
        name: "luotopia_notifications_list",
        label: "校园通知",
        description: "列出已发布的校园通知（只读，分页）。",
        parameters: Type.Object({
            offset: Type.Optional(Type.Integer({ minimum: 0 })),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "notifications_list",
    },
    {
        name: "luotopia_school_timetable_search_courses",
        label: "全校课表检索",
        description: "在全校课表中按关键词检索课程与教学班（只读）。term_key 省略时使用最新学期。",
        parameters: Type.Object({
            keyword: Type.String(),
            term_key: Type.Optional(Type.String()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "school_timetable_search_courses",
    },
    {
        name: "luotopia_course_review_subject",
        label: "课程评价概览",
        description: "查询某课程+教师组合的评价聚合概览（只读）。",
        parameters: Type.Object({
            course_id: Type.String(),
            teacher_id: Type.String(),
        }),
        forward: "course_review_subject",
    },
    {
        name: "luotopia_course_review_list_reviews",
        label: "课程评价正文",
        description: "列出某课程+教师组合的评价正文（只读，需要用户在 Luotopia 内已兑换查询权限）。",
        parameters: Type.Object({
            course_id: Type.String(),
            teacher_id: Type.String(),
            cursor: Type.Optional(Type.String()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "course_review_list_reviews",
    },
    {
        name: "luotopia_timetable_current",
        label: "我的课表",
        description: "查询当前用户的教务课表（只读）。year/semester 省略时按当前日期推算；需要用户在 App 内授权武大会话。",
        parameters: Type.Object({
            year: Type.Optional(Type.Integer({ minimum: 2000, maximum: 2100 })),
            semester: Type.Optional(Type.Integer({ minimum: 1, maximum: 3 })),
        }),
        forward: "timetable_current",
    },
    {
        name: "luotopia_scores_list",
        label: "我的成绩",
        description: "查询当前用户的教务成绩（只读）。year/semester 省略时查询全部；需要用户在 App 内授权武大会话。",
        parameters: Type.Object({
            year: Type.Optional(Type.Integer({ minimum: 2000, maximum: 2100 })),
            semester: Type.Optional(Type.Integer({ minimum: 1, maximum: 3 })),
        }),
        forward: "scores_list",
    },
    {
        name: "luotopia_classroom_search",
        label: "空闲教室",
        description: "查询指定校区、周次、星期的空闲教室（只读）。需要用户在 App 内授权武大会话。",
        parameters: Type.Object({
            campus: Type.String(),
            week: Type.Integer({ minimum: 1, maximum: 60 }),
            weekday: Type.Integer({ minimum: 1, maximum: 7 }),
            building: Type.Optional(Type.String()),
        }),
        forward: "classroom_search",
    },
];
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
export function registerLuotopiaTools(api) {
    const account = resolveLuotopiaAccount({ cfg: api.config, accountId: null });
    if (!account.configured || !account.config.serviceToken) {
        return;
    }
    const client = new LuotopiaClient({
        baseUrl: resolveBaseUrl(account.config),
        channelToken: account.config.channelToken ?? "",
        serviceToken: account.config.serviceToken,
    });
    for (const spec of TOOLS) {
        api.registerTool((ctx) => {
            const sender = resolveSender(ctx);
            if (!sender) {
                return null;
            }
            const userId = sender.slice("luotopia:".length);
            return {
                name: spec.name,
                label: spec.label,
                description: spec.description,
                parameters: spec.parameters,
                resultContentSource: "network",
                async execute(_toolCallId, params) {
                    const result = await client.callTool(spec.forward, userId, params ?? {});
                    if (result?.isError) {
                        const error = result.error;
                        return {
                            content: [
                                {
                                    type: "text",
                                    text: `工具错误（${error?.code ?? "unknown"}）：${error?.message ?? "调用失败"}`,
                                },
                            ],
                            details: { isError: true },
                        };
                    }
                    return {
                        content: [
                            { type: "text", text: JSON.stringify(result?.content ?? result) },
                        ],
                        details: undefined,
                    };
                },
            };
        }, { name: spec.name, workspaceAccess: false });
    }
    registerWhuHttpTool(api, client);
}
