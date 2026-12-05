"use strict";

const fields = [
  {id: "course", label: "所属课程（可留空）", maxLength: 64},
  {
    "id": "name",
    "label": "资料标题",
    "maxLength": 64
  },
  {
    "id": "value",
    "label": "资料 HTTPS 链接",
    "maxLength": 256
  }
];
const help = "填写所属课程整理资料；课程和关键词可组合检索，关键词匹配标题与链接。旧收藏归入“未分类”。选中检索结果后可生成分享文本，长按全选并复制发给同学。";
const storageKey = "records-v1";

function page(records, expanded, message = "", draft = {}, applied = {courseFilter: "", query: ""}) {
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "button", id: "save", label: "收藏资料", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  nodes.push({type: "input", id: "courseFilter", label: "按课程检索（留空显示全部）", value: draft.courseFilter || "", maxLength: 64});
  nodes.push({type: "input", id: "query", label: "标题或链接关键词", value: draft.query || "", maxLength: 64});
  nodes.push({type: "button", id: "search", label: "检索资料", actionId: "search"});
  const courseFilter = (applied.courseFilter || "").trim().toLowerCase();
  const query = (applied.query || "").trim().toLowerCase();
  const visible = records.filter(record => (record.course || "未分类").toLowerCase().includes(courseFilter) && (record.name + " " + record.value).toLowerCase().includes(query));
  nodes.push({type: "text", id: "count", text: "找到 " + visible.length + " 条 / 共 " + records.length + " 条收藏" + (applied.courseFilter || applied.query ? " · 当前检索：" + (applied.courseFilter || "全部课程") + " / " + (applied.query || "全部关键词") : "")});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (visible.length) {
    nodes.push({type: "list", id: "records", items: visible.map(record => ({
      id: record.id, title: record.name, subtitle: (record.course || "未分类") + " · " + record.value
    }))});
    nodes.push({
      type: "select", id: "selection", label: "选择资料",
      value: visible.some(record => record.id === draft.selection) ? draft.selection : visible[0].id,
      options: visible.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    nodes.push({type: "button", id: "share", label: "生成分享文本", actionId: "share"});
    const selected = visible.find(record => record.id === draft.selection) || visible[0];
    const shareText = (selected.course ? selected.course + " · " : "") + selected.name + "\n" + selected.value;
    if (draft.shareText === shareText) {
      nodes.push({type: "input", id: "shareText", label: "长按全选并复制", value: draft.shareText, multiline: true, maxLength: 390});
    }
    nodes.push({type: "button", id: "remove", label: "移除所选资料", actionId: "remove"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "使用说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: help});
  return {state: {expanded, records, applied}, view: {title: "学习资料共享", nodes}};
}

function validValue(value) {
  return /^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}(?:[/?#][^\s\\]*)?$/i.test(value);
}

async function handleAction(request, context) {
  const input = request.input;
  const storage = context.host.storage;
  let records;
  try { records = (await storage.get(storageKey)) || []; }
  catch (_) { return page(request.state.records || [], request.state.expanded, "读取失败，请点击查看已保存记录重试。", input, request.state.applied); }
  const expanded = request.state.expanded;
  const applied = request.actionId === "search" ? {courseFilter: input.courseFilter || "", query: input.query || ""} : request.state.applied;
  const show = (items, open, message = "", draft = input) => page(items, open, message, draft, applied);
  if (["load", "search"].includes(request.actionId)) {
    return show(records, expanded, "共 " + records.length + " 条收藏", {...input, shareText: ""});
  }
  if (request.actionId === "share") {
    const selected = records.find(record => record.id === input.selection);
    if (!selected) return show(records, expanded, "资料已更新，请重新选择。", input);
    return show(records, expanded, "", {...input, shareText: (selected.course ? selected.course + " · " : "") + selected.name + "\n" + selected.value});
  }
  if (request.actionId === "remove") {
    const remaining = records.filter(record => record.id !== input.selection);
    if (remaining.length === records.length) return show(records, expanded, "所选记录已更新，请重新选择。", input);
    await storage.set(storageKey, remaining);
    return show(remaining, expanded, "移除所选资料完成", {...input, shareText: ""});
  }
  const name = input.name.trim();
  const value = input.value.trim();
  const course = (input.course || "").trim();
  if (!name || !validValue(value)) return show(records, expanded, "请填写资料标题和有效的 HTTPS 链接。", input);
  if (records.some(record => record.name === name && record.value === value && (record.course || "") === course)) {
    return show(records, expanded, "这条记录已经保存。", input);
  }
  if (records.length >= 24) return show(records, expanded, "最多保存 24 条，请先整理已有记录。", input);
  const id = Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 9);
  const updated = [{id, name, value, course}, ...records];
  await storage.set(storageKey, updated);
  return show(updated, expanded, "已保存：" + name, {...input, name: "", value: "", shareText: ""});
}

globalThis.luotopiaPlugin = {
  apiVersion: 1,
  async render(request, context) {
    try { return page((await context.host.storage.get(storageKey)) || [], false); }
    catch (_) { return page([], false, "读取失败，请点击查看已保存记录重试。"); }
  },
  onAction(request, context) {
    if (request.actionId === "details") {
      return page(request.state.records || [], !request.state.expanded, "", request.input || {}, request.state.applied);
    }
    if (!["load", "search", "save", "remove", "share"].includes(request.actionId)) throw new Error("INVALID_INPUT");
    return handleAction(request, context);
  }
};
