"use strict";

const fields = [
  {
    "id": "name",
    "label": "书名",
    "maxLength": 64
  },
  {
    "id": "value",
    "label": "到期日期（YYYY-MM-DD）",
    "maxLength": 10
  }
];
const help = "登记自己的借阅记录。归还图书后选择对应记录，点击标记已归还。记录保存在本机。";
const storageKey = "records-v1";

function page(records, expanded, message = "", draft = {}) {
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "button", id: "save", label: "登记借阅", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (records.length) {
    nodes.push({type: "list", id: "records", items: records.map(record => ({
      id: record.id, title: record.name, subtitle: record.value
    }))});
    nodes.push({
      type: "select", id: "selection", label: "已归还的书",
      value: records[0].id,
      options: records.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    
    nodes.push({type: "button", id: "remove", label: "标记已归还", actionId: "remove"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "使用说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: help});
  return {state: {expanded, records}, view: {title: "图书借阅", nodes}};
}

function validValue(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(value + "T00:00:00Z");
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

async function handleAction(request, context) {
  const input = request.input;
  const storage = context.host.storage;
  const records = (await storage.get(storageKey)) || [];
  const expanded = request.state.expanded;
  if (request.actionId === "load") {
    return page(records, expanded, "共 " + records.length + " 本待归还", input);
  }
  if (request.actionId === "remove") {
    const remaining = records.filter(record => record.id !== input.selection);
    if (remaining.length === records.length) return page(records, expanded, "所选记录已更新，请重新选择。", input);
    await storage.set(storageKey, remaining);
    return page(remaining, expanded, "标记已归还完成", input);
  }
  const name = input.name.trim();
  const value = input.value.trim();
  if (!name || !validValue(value)) return page(records, expanded, "请填写书名和有效的到期日期，例如 2026-12-31。", input);
  if (records.some(record => record.name === name && record.value === value)) {
    return page(records, expanded, "这条记录已经保存。", input);
  }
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
