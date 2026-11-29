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
const help = "数据保存在本机。相同课程名称归为一组，平均分按记录条数计算。";
const storageKey = "records-v1";

function page(records, expanded, message = "", draft = {}) {
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "button", id: "save", label: "保存成绩", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (records.length) {
    nodes.push({type: "list", id: "records", items: records.map(record => ({
      id: record.id, title: record.name, subtitle: record.value
    }))});
    nodes.push({
      type: "select", id: "selection", label: "选择成绩记录",
      value: records[0].id,
      options: records.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    const totals = new Map();
    for (const record of records) {
      const group = totals.get(record.name) || {count: 0, sum: 0};
      group.count += 1;
      group.sum += Number(record.value);
      totals.set(record.name, group);
    }
    nodes.push({type: "list", id: "averages", items: Array.from(totals, ([name, group], index) => ({
      id: String(index), title: name, subtitle: group.count + " 条 · 平均 " + (group.sum / group.count).toFixed(2) + " 分"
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
  const records = (await storage.get(storageKey)) || [];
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
  apiVersion: 1,
  render() { return page([], false); },
  onAction(request, context) {
    if (request.actionId === "details") {
      return page(request.state.records || [], !request.state.expanded, "", request.input || {});
    }
    if (!["load", "save", "remove"].includes(request.actionId)) throw new Error("INVALID_INPUT");
    return handleAction(request, context);
  }
};
