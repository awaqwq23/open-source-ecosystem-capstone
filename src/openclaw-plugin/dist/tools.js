import { Type } from "typebox";
import { LuotopiaClient } from "./client.js";
import { resolveBaseUrl, resolveLuotopiaAccount } from "./config.js";
import { registerWhuHttpTool } from "./whu_http.js";
const TOOLS = [
    {
        name: "luotopia_app_tools",
        label: "App 工具目录",
        description: "列出当前用户 App 内模块与已启用插件注册的 AI 原生接口。调用 App 内模块或插件前，先调用本工具获取工具名、说明与参数 schema。",
        parameters: Type.Object({}),
        forward: "",
        kind: "app_list",
    },
    {
        name: "luotopia_app_call",
        label: "调用 App 工具",
        description: "调用 App 内模块或已启用插件注册的 AI 工具。先用 luotopia_app_tools 获取工具名和参数 schema，arguments 必须符合该 schema。",
        parameters: Type.Object({
            tool: Type.String(),
            arguments: Type.Optional(Type.Record(Type.String(), Type.Any())),
        }),
        forward: "",
        kind: "app_call",
    },
    {
        name: "luotopia_agenda_list_items",
        label: "我的清单",
        description: "查询当前用户的清单事项（日程、任务、备忘、课程），可按时间范围、类型与完成状态筛选。只读；需要账号已开通跨端同步。",
        parameters: Type.Object({
            from: Type.Optional(Type.String({ description: "起始时间，RFC3339 或 YYYY-MM-DD" })),
            to: Type.Optional(Type.String({ description: "结束时间，RFC3339 或 YYYY-MM-DD" })),
            type: Type.Optional(Type.Union([
                Type.Literal("task"),
                Type.Literal("schedule"),
                Type.Literal("memo"),
                Type.Literal("course"),
            ])),
            completed: Type.Optional(Type.Boolean()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 100 })),
        }),
        forward: "agenda_list_items",
    },
    {
        name: "luotopia_timetable_list",
        label: "我的课表列表",
        description: "列出当前用户同步到服务端的课表（名称、来源、学期、是否选中）。只读；需要账号已开通跨端同步。",
        parameters: Type.Object({}),
        forward: "timetable_list",
    },
    {
        name: "luotopia_timetable_courses",
        label: "我的课表课程",
        description: "查询当前用户某个课表或时间范围内的课程安排（时间、地点、教师、周次）。只读；需要账号已开通跨端同步。",
        parameters: Type.Object({
            timetable_id: Type.Optional(Type.String()),
            from: Type.Optional(Type.String({ description: "起始时间，RFC3339 或 YYYY-MM-DD" })),
            to: Type.Optional(Type.String({ description: "结束时间，RFC3339 或 YYYY-MM-DD" })),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 300 })),
        }),
        forward: "timetable_courses",
    },
    {
        name: "luotopia_info_list_feeds",
        label: "信息源列表",
        description: "列出校园信息源（微信公众号、RSS、武大新闻网、社区等）。只读。",
        parameters: Type.Object({}),
        forward: "info_list_feeds",
    },
    {
        name: "luotopia_info_list_articles",
        label: "信息文章列表",
        description: "按信息源或平台列出文章摘要；可按关键词搜索与游标分页。只读。不传 feed_id 时按平台时间线返回。",
        parameters: Type.Object({
            feed_id: Type.Optional(Type.String()),
            platform: Type.Optional(Type.String({ description: "wechat_mp、rss、weibo 或 xiaohongshu" })),
            q: Type.Optional(Type.String()),
            cursor: Type.Optional(Type.String()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "info_list_articles",
    },
    {
        name: "luotopia_info_get_article",
        label: "信息文章正文",
        description: "按文章 ID 读取信息文章正文。只读。",
        parameters: Type.Object({
            article_id: Type.Integer({ minimum: 1 }),
        }),
        forward: "info_get_article",
    },
    {
        name: "luotopia_study_materials_overview",
        label: "学习资料概览",
        description: "查询学习资料库的课程数量、分类与最近同步信息。只读。",
        parameters: Type.Object({}),
        forward: "study_materials_overview",
    },
    {
        name: "luotopia_study_materials_courses",
        label: "学习资料课程",
        description: "按分类或关键词检索学习资料课程，支持分页。只读。",
        parameters: Type.Object({
            category: Type.Optional(Type.String()),
            q: Type.Optional(Type.String()),
            offset: Type.Optional(Type.Integer({ minimum: 0 })),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "study_materials_courses",
    },
    {
        name: "luotopia_study_materials_entries",
        label: "学习资料目录",
        description: "列出某课程的目录项（文件与子目录）。只读。",
        parameters: Type.Object({
            course_id: Type.String(),
            parent: Type.Optional(Type.String()),
        }),
        forward: "study_materials_entries",
    },
    {
        name: "luotopia_study_materials_entry",
        label: "学习资料条目",
        description: "查询某课程内指定路径的条目元数据（不下载文件内容）。只读。",
        parameters: Type.Object({
            course_id: Type.String(),
            path: Type.String(),
        }),
        forward: "study_materials_entry",
    },
    {
        name: "luotopia_study_materials_search",
        label: "学习资料搜索",
        description: "在学习资料库中全局搜索关键词。只读。",
        parameters: Type.Object({
            q: Type.String(),
            category: Type.Optional(Type.String()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "study_materials_search",
    },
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
        name: "luotopia_school_timetable_terms",
        label: "全校课表学期",
        description: "列出全校课表已发布的学期（只读）。",
        parameters: Type.Object({}),
        forward: "school_timetable_terms",
    },
    {
        name: "luotopia_school_timetable_search_courses",
        label: "全校课表检索",
        description: "在全校课表中按关键词与高级筛选检索课程（按课程头聚合，只读）。term_key 省略时使用最新学期；支持关键词、课程名、教师、教学班、开课院系、面向院系、年级、专业、类别、性质、类型等筛选与分页。",
        parameters: Type.Object({
            term_key: Type.Optional(Type.String()),
            keyword: Type.Optional(Type.String()),
            course_name: Type.Optional(Type.String()),
            teacher: Type.Optional(Type.String()),
            teaching_class: Type.Optional(Type.String()),
            open_department: Type.Optional(Type.String()),
            student_college: Type.Optional(Type.String()),
            grade: Type.Optional(Type.String()),
            major: Type.Optional(Type.String()),
            course_category: Type.Optional(Type.String()),
            department_or_college: Type.Optional(Type.String()),
            open_type: Type.Optional(Type.String()),
            course_nature: Type.Optional(Type.String()),
            limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 80 })),
            offset: Type.Optional(Type.Integer({ minimum: 0 })),
        }),
        forward: "school_timetable_search_courses",
    },
    {
        name: "luotopia_school_timetable_class_detail",
        label: "教学班详情",
        description: "查询某教学班的课程、教师、排课与面向对象详情（只读）。",
        parameters: Type.Object({
            offering_id: Type.String(),
            term_key: Type.Optional(Type.String()),
        }),
        forward: "school_timetable_class_detail",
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
        description: "查询当前用户的教务课表摘要（只读）。year/semester 省略时按当前日期推算；需要用户在 App 内授权武大会话。",
        parameters: Type.Object({
            year: Type.Optional(Type.Integer({ minimum: 2000, maximum: 2100 })),
            semester: Type.Optional(Type.Integer({ minimum: 1, maximum: 3 })),
        }),
        forward: "timetable_current",
    },
    {
        name: "luotopia_timetable_import_preview",
        label: "课表导入预览",
        description: "按 App 课表导入的展开规则预览教务课表：逐条给出星期、节次、周次、起止时间（可选每周日期），只读。",
        parameters: Type.Object({
            year: Type.Optional(Type.Integer({ minimum: 2000, maximum: 2100 })),
            semester: Type.Optional(Type.Integer({ minimum: 1, maximum: 3 })),
            include_dates: Type.Optional(Type.Boolean()),
        }),
        forward: "timetable_import_preview",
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
        name: "luotopia_scores_summary",
        label: "成绩汇总",
        description: "按 App 的 4.0 绩点公式汇总成绩：总 GPA、总学分、加权平均分与分学期汇总（只读）。",
        parameters: Type.Object({
            year: Type.Optional(Type.Integer({ minimum: 2000, maximum: 2100 })),
            semester: Type.Optional(Type.Integer({ minimum: 1, maximum: 3 })),
        }),
        forward: "scores_summary",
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
    {
        name: "luotopia_classroom_filters",
        label: "空闲教室筛选器",
        description: "查询空闲教室的当前学期与校区/楼栋筛选数据（只读）。",
        parameters: Type.Object({}),
        forward: "classroom_filters",
    },
    {
        name: "luotopia_sports_projects",
        label: "运动项目",
        description: "列出可预约的体育运动项目（只读）。",
        parameters: Type.Object({}),
        forward: "sports_projects",
    },
    {
        name: "luotopia_sports_venues",
        label: "运动场馆",
        description: "按关键词检索运动场馆；传 venue_id 时返回场馆详情（只读）。",
        parameters: Type.Object({
            keyword: Type.Optional(Type.String()),
            venue_id: Type.Optional(Type.Integer({ minimum: 1 })),
        }),
        forward: "sports_venues",
    },
    {
        name: "luotopia_sports_availability",
        label: "场馆可约时段",
        description: "查询某日某项目的可预约场地与时段；传 area_id 时查询具体场地区域（只读）。日期格式 YYYY-MM-DD。",
        parameters: Type.Object({
            date: Type.String(),
            sports_type_id: Type.Optional(Type.Integer({ minimum: 1 })),
            venue_id: Type.Optional(Type.Integer({ minimum: 1 })),
            area_id: Type.Optional(Type.Integer({ minimum: 1 })),
        }),
        forward: "sports_availability",
    },
    {
        name: "luotopia_sports_orders",
        label: "场馆订单",
        description: "查询运动场馆订单列表；传 order_no 时返回订单详情（只读）。",
        parameters: Type.Object({
            order_no: Type.Optional(Type.String()),
            sports_type_title: Type.Optional(Type.String()),
            status: Type.Optional(Type.String()),
            page: Type.Optional(Type.Integer({ minimum: 1 })),
            page_size: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "sports_orders",
    },
    {
        name: "luotopia_sports_rules",
        label: "场馆预约规则",
        description: "查询运动场馆预约规则（只读）。",
        parameters: Type.Object({}),
        forward: "sports_rules",
    },
    {
        name: "luotopia_sports_bulletins",
        label: "场馆公告",
        description: "查询运动场馆公告（只读，分页）。",
        parameters: Type.Object({
            page: Type.Optional(Type.Integer({ minimum: 1 })),
            page_size: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
        }),
        forward: "sports_bulletins",
    },
    {
        name: "luotopia_sports_blacklist",
        label: "场馆预约限制",
        description: "查询当前用户是否被限制预约运动场馆（只读）。",
        parameters: Type.Object({}),
        forward: "sports_blacklist",
    },
    {
        name: "luotopia_app_open",
        label: "打开应用页面",
        description: "返回 Luotopia App 内页面的深链（珞珈E卡、E卡付款码、自习座位预约、运动场馆预约）。最终回复必须以 Markdown 链接展示返回的 url；付款码、选座与下单支付必须由用户在 App 内完成，不要声称已代为执行。",
        parameters: Type.Object({
            target: Type.Union([
                Type.Literal("luojia_ecard"),
                Type.Literal("ecard_payment_code"),
                Type.Literal("seat_reservation"),
                Type.Literal("sports_reservation"),
            ]),
        }),
        forward: "app_open",
    },
];
const WRITE_TOOLS = [
    {
        name: "luotopia_sports_cancel_order",
        label: "取消场馆订单",
        description: "取消运动场馆订单（写操作）。第一次调用不要带 confirm，向用户复述订单号并取得明确同意后，再以 confirm=true 调用。",
        parameters: Type.Object({
            order_no: Type.String(),
            remark: Type.Optional(Type.String()),
            confirm: Type.Boolean(),
        }),
        forward: "sports_cancel_order",
    },
    {
        name: "luotopia_sports_apply_refund",
        label: "场馆订单退款",
        description: "申请运动场馆订单退款（写操作）。必须先取得用户明确同意，再以 confirm=true 调用。",
        parameters: Type.Object({
            order_no: Type.String(),
            remark: Type.Optional(Type.String()),
            confirm: Type.Boolean(),
        }),
        forward: "sports_apply_refund",
    },
    {
        name: "luotopia_sports_delete_order",
        label: "删除场馆订单记录",
        description: "删除运动场馆订单记录（写操作）。必须先取得用户明确同意，再以 confirm=true 调用。",
        parameters: Type.Object({
            order_no: Type.String(),
            confirm: Type.Boolean(),
        }),
        forward: "sports_delete_order",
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
    if (!account.configured) {
        return;
    }
    const client = new LuotopiaClient({
        baseUrl: resolveBaseUrl(account.config),
        channelToken: account.config.channelToken ?? "",
        serviceToken: account.config.serviceToken ?? "",
    });
    const specs = (account.config.allowWrites ? [...TOOLS, ...WRITE_TOOLS] : TOOLS).filter((spec) => {
        if (spec.kind === "app_list" || spec.kind === "app_call") {
            return Boolean(account.config.serviceToken);
        }
        return true;
    });
    for (const spec of specs) {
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
                    if (spec.kind === "app_list") {
                        const tools = await client.listAppTools(userId);
                        return {
                            content: [
                                {
                                    type: "text",
                                    text: tools.length === 0
                                        ? "当前用户还没有可用的 App 内 AI 工具。请先在 App 中打开小珞.bot 授权并保持 App 运行。"
                                        : JSON.stringify({ tools }),
                                },
                            ],
                            details: undefined,
                        };
                    }
                    if (spec.kind === "app_call") {
                        const tool = String(params?.tool ?? "").trim();
                        if (!tool) {
                            return {
                                content: [{ type: "text", text: "工具错误（invalid_argument）：缺少 tool。" }],
                                details: { isError: true },
                            };
                        }
                        const rawArguments = params?.arguments;
                        const args = rawArguments && typeof rawArguments === "object" && !Array.isArray(rawArguments)
                            ? rawArguments
                            : {};
                        const result = await client.callAppTool(userId, tool, args);
                        if (result?.isError) {
                            return {
                                content: [
                                    {
                                        type: "text",
                                        text: `工具错误（${result.error?.code ?? "unknown"}）：${result.error?.message ?? "App 内模块调用失败"}`,
                                    },
                                ],
                                details: { isError: true },
                            };
                        }
                        return {
                            content: [
                                { type: "text", text: JSON.stringify(result.content ?? null) },
                            ],
                            details: undefined,
                        };
                    }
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
