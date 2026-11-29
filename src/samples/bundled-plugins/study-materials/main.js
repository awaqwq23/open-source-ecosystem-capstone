"use strict";

const fields = [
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
const help = "保存资料后选中条目，点击生成分享文本，在文本框内长按全选并复制，即可发给同学。";
const storageKey = "records-v1";

function page(records, expanded, message = "", draft = {}) {
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "button", id: "save", label: "收藏资料", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (records.length) {
    nodes.push({type: "list", id: "records", items: records.map(record => ({
      id: record.id, title: record.name, subtitle: record.value
    }))});
    nodes.push({
      type: "select", id: "selection", label: "选择资料",
      value: records.some(record => record.id === draft.selection) ? draft.selection : records[0].id,
      options: records.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    nodes.push({type: "button", id: "share", label: "生成分享文本", actionId: "share"});
    if (draft.shareText) {
      nodes.push({type: "input", id: "shareText", label: "长按全选并复制", value: draft.shareText, multiline: true, maxLength: 340});
    }
    nodes.push({type: "button", id: "remove", label: "移除所选资料", actionId: "remove"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "使用说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: help});
  return {state: {expanded, records}, view: {title: "学习资料共享", nodes}};
}

function validValue(value) {
  return /^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}(?:[/?#][^\s\\]*)?$/i.test(value);
}

async function handleAction(request, context) {
  const input = request.input;
  const storage = context.host.storage;
  const records = (await storage.get(storageKey)) || [];
  const expanded = request.state.expanded;
  if (request.actionId === "load") {
    return page(records, expanded, "共 " + records.length + " 条收藏", input);
  }
  if (request.actionId === "share") {
    const selected = records.find(record => record.id === input.selection);
    if (!selected) return page(records, expanded, "资料已更新，请重新选择。", input);
    return page(records, expanded, "", {...input, shareText: selected.name + "\n" + selected.value});
  }
  if (request.actionId === "remove") {
    const remaining = records.filter(record => record.id !== input.selection);
    if (remaining.length === records.length) return page(records, expanded, "所选记录已更新，请重新选择。", input);
    await storage.set(storageKey, remaining);
    return page(remaining, expanded, "移除所选资料完成", input);
  }
  const name = input.name.trim();
  const value = input.value.trim();
  if (!name || !validValue(value)) return page(records, expanded, "请填写资料标题和有效的 HTTPS 链接。", input);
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
    if (!["load", "save", "remove", "share"].includes(request.actionId)) throw new Error("INVALID_INPUT");
    return handleAction(request, context);
  }
};
