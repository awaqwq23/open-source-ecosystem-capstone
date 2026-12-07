"use strict";

const fields = [
  {
    "id": "name",
    "label": "课程名称",
    "maxLength": 64
  },
  {
    "id": "value",
    "label": "百分制成绩（0～100）",
    "maxLength": 6
  }
];
const help = "仅统计本机录入的个人成绩样本，不代表全班或全校给分。相同课程名称归为一组，每条记录计一个样本；分布按低于60、60至不足70、70至不足80、80至不足90、90～100 分统计。";
const storageKey = "records-v1";

function page(records, expanded, message = "", draft = {}) {
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "text", id: "scope", text: "本机个人成绩样本 · 每条记录计一个样本"});
  nodes.push({type: "button", id: "save", label: "保存成绩", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (records.length) {
    nodes.push({type: "list", id: "records", items: records.map(record => ({
      id: record.id, title: record.name, subtitle: record.value
    }))});
    nodes.push({
      type: "select", id: "selection", label: "选择成绩记录",
      value: records.some(record => record.id === draft.selection) ? draft.selection : records[0].id,
      options: records.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    const totals = new Map();
    for (const record of records) {
      const group = totals.get(record.name) || {count: 0, sum: 0, bands: [0, 0, 0, 0, 0]};
      group.count += 1;
      group.sum += Number(record.value);
      const score = Number(record.value);
      group.bands[score < 60 ? 0 : score < 70 ? 1 : score < 80 ? 2 : score < 90 ? 3 : 4] += 1;
      totals.set(record.name, group);
    }
    nodes.push({type: "list", id: "averages", items: Array.from(totals, ([name, group], index) => ({
      id: String(index), title: name, subtitle: "个人样本 " + group.count + " 条 · 均值 " + (group.sum / group.count).toFixed(2) + " 分\n" + ["<60", "60～<70", "70～<80", "80～<90", "90～100"].map((label, i) => label + "：" + group.bands[i]).join(" · ")
    }))});
    nodes.push({type: "button", id: "remove", label: "移除所选成绩", actionId: "remove"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "使用说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: help});
  return {state: {expanded, records}, view: {title: "课程给分", nodes}};
}

function validValue(value) {
  return /^(?:0|[1-9]\d?|100)(?:\.\d{1,2})?$/.test(value) && Number(value) <= 100;
}

async function handleAction(request, context) {
  const input = request.input;
  const storage = context.host.storage;
  let records;
  try { records = (await storage.get(storageKey)) || []; }
  catch (_) { return page(request.state.records || [], request.state.expanded, "读取失败，请点击查看已保存记录重试。", input); }
  const expanded = request.state.expanded;
  if (request.actionId === "load") {
    return page(records, expanded, "共 " + records.length + " 条个人成绩记录", input);
  }
  if (request.actionId === "remove") {
    const remaining = records.filter(record => record.id !== input.selection);
    if (remaining.length === records.length) return page(records, expanded, "所选记录已更新，请重新选择。", input);
    await storage.set(storageKey, remaining);
    return page(remaining, expanded, "移除所选成绩完成", input);
  }
  const name = input.name.trim();
  const value = input.value.trim();
  if (!name || !validValue(value)) return page(records, expanded, "请输入课程名和 0～100 的成绩，最多保留两位小数。", input);
  if (records.length >= 24) return page(records, expanded, "最多保存 24 条，请先整理已有记录。", input);
  const id = Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 9);
  const updated = [{id, name, value}, ...records];
  await storage.set(storageKey, updated);
  return page(updated, expanded, "已保存：" + name);
}

globalThis.luotopiaPlugin = {
  apiVersion: 3,
  async render(request, context) {
    try { return page((await context.host.storage.get(storageKey)) || [], false); }
    catch (_) { return page([], false, "读取失败，请点击查看已保存记录重试。"); }
  },
  async aiTool(request, context) {
    if (request.name !== "stats") throw new Error("INVALID_INPUT");
    const records = (await context.host.storage.get(storageKey)) || [];
    const nameFilter = typeof request.arguments.name === "string" ? request.arguments.name.trim() : "";
    const totals = new Map();
    for (const record of records) {
      const group = totals.get(record.name) || {count: 0, sum: 0, bands: [0, 0, 0, 0, 0]};
      const score = Number(record.value);
      group.count += 1;
      group.sum += score;
      group.bands[score < 60 ? 0 : score < 70 ? 1 : score < 80 ? 2 : score < 90 ? 3 : 4] += 1;
      totals.set(record.name, group);
    }
    const items = Array.from(totals, ([name, group]) => ({
      name,
      samples: group.count,
      average: Number((group.sum / group.count).toFixed(2)),
      bands: {
        under60: group.bands[0],
        from60: group.bands[1],
        from70: group.bands[2],
        from80: group.bands[3],
        from90: group.bands[4]
      }
    })).filter(item => !nameFilter || item.name.includes(nameFilter));
    return {items, total_records: records.length};
  },
  onAction(request, context) {
    if (request.actionId === "details") {
      return page(request.state.records || [], !request.state.expanded, "", request.input || {});
    }
    if (!["load", "save", "remove"].includes(request.actionId)) throw new Error("INVALID_INPUT");
    return handleAction(request, context);
  }
};
