"use strict";
const dishes = [
    ["beef", "番茄牛肉面", "文理学部", "16"],
    ["hotdry", "芝麻热干面", "文理学部", "7"],
    ["tofu", "香菇豆腐饭", "文理学部", "10"],
    ["fish", "酸菜鱼片饭", "工学部", "18"],
    ["chicken", "香煎鸡排饭", "工学部", "15"],
    ["noodles", "青菜鸡蛋汤面", "工学部", "9"],
    ["curry", "咖喱土豆鸡", "信息学部", "14"],
    ["dumplings", "白菜香菇水饺", "信息学部", "12"],
    ["egg", "番茄炒蛋盖饭", "信息学部", "11"],
    ["lotus", "莲藕排骨汤饭", "医学部", "17"],
    ["corn", "玉米杂粮碗", "医学部", "12"],
    ["wonton", "鲜肉小馄饨", "医学部", "10"],
];
const storeKey = "mealPrefs";
const disclaimer = "模拟菜单 · 学部、餐品和价格仅供体验，不代表实际供应。";
const title = (id, text) => ({ type: "text", id, text });
const btn = (id, label, primary = false) => ({ type: "button", id, label, actionId: id, style: primary ? "primary" : "secondary" });
const label = (d) => d[1] + " · " + d[2] + " · ¥" + d[3];
async function load(ctx) {
    const raw = await ctx.host.storage.get(storeKey);
    const obj = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {};
    function ids(v) { return Array.isArray(v) ? [...new Set(v.filter((id) => dishes.some(d => d[0] === id)))] : []; }
    return { picks: ids(obj.picks), recent: ids(obj.recent).slice(0, 3), rotate: obj.rotate !== false };
}
function editor(p, error = false) {
    const nodes = [title("message", error ? "至少选一道愿意吃的菜" : "先选出你愿意吃的菜"), title("demo", disclaimer),
        btn("saveDraw", "保存预选并抽一顿", true), btn("save", "只保存名单"),
        { type: "toggle", id: "rotate", label: "优先避开最近三次抽到的菜", value: p.rotate }];
    for (const d of dishes)
        nodes.push({ type: "toggle", id: d[0], label: label(d), value: p.picks.includes(d[0]) });
    nodes.push(btn("finish", "保存预选并抽一顿", true));
    return { state: null, view: { title: "我的餐品预选", nodes } };
}
function home(p) {
    const dish = dishes.find(d => d[0] === p.recent[0] && p.picks.includes(d[0]));
    return { state: null, view: { title: "今天吃什么", nodes: [
                title("message", dish ? dish[1] : "预选名单已保存"),
                title("detail", dish ? dish[2] + " · 模拟参考价 ¥" + dish[3] : "从选好的菜里抽出这一顿。"),
                btn("draw", dish ? "再抽一道" : "随机抽一顿", true), btn("edit", "调整预选名单"),
                title("pool", "已选 " + p.picks.length + " 道 · " + dishes.filter(d => p.picks.includes(d[0])).map(d => d[1]).join("、")),
                title("demo", disclaimer)
            ] } };
}
function draw(p) {
    let pool = p.picks;
    if (p.rotate) {
        for (let n = p.recent.length; n > 0; n--) {
            const fresh = p.picks.filter(id => !p.recent.slice(0, n).includes(id));
            if (fresh.length) {
                pool = fresh;
                break;
            }
        }
    }
    const id = pool[Math.floor(Math.random() * pool.length)];
    p.recent = [id, ...p.recent.filter(x => x !== id)].slice(0, 3);
}
globalThis.luotopiaPlugin = {
    apiVersion: 1,
    async render(_, ctx) { const p = await load(ctx); return p.picks.length ? home(p) : editor(p); },
    async onAction(req, ctx) {
        const p = await load(ctx);
        if (req.actionId === "edit")
            return editor(p);
        if (["save", "saveDraw", "finish"].includes(req.actionId)) {
            p.picks = dishes.filter(d => req.input[d[0]] === true).map(d => d[0]);
            p.rotate = req.input.rotate === true;
            if (!p.picks.length)
                return editor(p, true);
        }
        else if (req.actionId !== "draw")
            throw Error("INVALID_INPUT");
        if (!p.picks.length)
            return editor(p, true);
        if (req.actionId !== "save")
            draw(p);
        await ctx.host.storage.set(storeKey, { ...p });
        return home(p);
    }
};
