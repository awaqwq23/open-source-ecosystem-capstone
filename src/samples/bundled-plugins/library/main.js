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
const help = "登记自己的借阅记录。归还图书后选择对应记录，点击标记已归还。记录保存在本机，归还后保留历史。按设备当地日期提示今日到期、3 天内到期和逾期。台账最多 100 条（含历史），待归还最多 24 本。满额时可选择一条归还历史并永久删除，以腾出位置。";
const storageKey = "records-v1";

function localDate() {
  const date = new Date();
  return date.getFullYear() + "-" + String(date.getMonth() + 1).padStart(2, "0") + "-" + String(date.getDate()).padStart(2, "0");
}

function dueStatus(value) {
  const days = Math.round((Date.parse(value + "T00:00:00Z") - Date.parse(localDate() + "T00:00:00Z")) / 86400000);
  return days < 0 ? "逾期 " + -days + " 天" : days === 0 ? "今日到期" : days <= 3 ? "3 天内到期 · 剩余 " + days + " 天" : "剩余 " + days + " 天";
}

function page(allRecords, expanded, message = "", draft = {}) {
  const records = allRecords.filter(record => !record.returnedAt);
  const history = allRecords.filter(record => record.returnedAt);
  const nodes = fields.map(field => ({
    type: "input", id: field.id, label: field.label,
    value: draft[field.id] || "", maxLength: field.maxLength
  }));
  nodes.push({type: "text", id: "source", text: "本机手动台账 · 由你登记，未连接学校图书馆"});
  nodes.push({type: "button", id: "save", label: "登记借阅", actionId: "save"});
  nodes.push({type: "button", id: "load", label: "查看已保存记录", actionId: "load"});
  if (message) nodes.push({type: "text", id: "notice", text: message});
  if (records.length) {
    nodes.push({type: "list", id: "records", items: records.map(record => ({
      id: record.id, title: record.name, subtitle: record.value + " · " + dueStatus(record.value)
    }))});
    nodes.push({
      type: "select", id: "selection", label: "已归还的书",
      value: records[0].id,
      options: records.map(record => ({value: record.id, label: record.name.slice(0, 60) + " · " + record.value.slice(0, 48)}))
    });
    
    nodes.push({type: "button", id: "remove", label: "标记已归还", actionId: "remove"});
  }
  if (history.length) {
    nodes.push({type: "text", id: "historyTitle", text: "归还历史 · " + history.length + " 本"});
    nodes.push({type: "list", id: "history", items: history.map(record => ({
      id: record.id, title: record.name, subtitle: "到期 " + record.value + " · 归还 " + record.returnedAt
    }))});
    nodes.push({type: "select", id: "historySelection", label: "选择要永久删除的归还历史",
      value: "choose-history",
      options: [{value: "choose-history", label: "请先选择要删除的一条历史"}, ...history.slice(0, 99).map(record => ({value: record.id, label: record.name.slice(0, 60) + " · 归还 " + record.returnedAt}))]
    });
    if (history.length > 99) nodes.push({type: "text", id: "historyLimit", text: "删除选项暂列前 99 条；删除一条后可选择全部剩余历史。"});
    nodes.push({type: "button", id: "deleteHistory", label: "永久删除所选归还历史", actionId: "deleteHistory"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "使用说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: help});
  return {state: {expanded, records: allRecords}, view: {title: "图书借阅", nodes}};
}

function validValue(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(value + "T00:00:00Z");
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

async function handleAction(request, context) {
  const input = request.input || {};
  const storage = context.host.storage;
  const records = (await storage.get(storageKey)) || [];
  const expanded = request.state.expanded;
  if (request.actionId === "load") {
    return page(records, expanded, "共 " + records.filter(record => !record.returnedAt).length + " 本待归还", input);
  }
  if (request.actionId === "deleteHistory") {
    if (!input.historySelection || input.historySelection === "choose-history") return page(records, expanded, "请先明确选择要永久删除的一条归还历史。", input);
    const selected = records.find(record => record.id === input.historySelection && record.returnedAt);
    if (!selected) return page(records, expanded, "所选归还历史已更新，请重新选择。", input);
    const remaining = records.filter(record => record !== selected);
    try { await storage.set(storageKey, remaining); }
    catch (_) { return page(records, expanded, "保存失败，请重试。", input); }
    return page(remaining, expanded, "已永久删除所选归还历史", input);
  }
  if (request.actionId === "remove") {
    const selected = records.find(record => record.id === input.selection && !record.returnedAt);
    if (!selected) return page(records, expanded, "所选记录已更新，请重新选择。", input);
    const remaining = records.map(record => record === selected ? {...record, returnedAt: localDate()} : record);
    try { await storage.set(storageKey, remaining); }
    catch (_) { return page(records, expanded, "保存失败，请重试。", input); }
    return page(remaining, expanded, "标记已归还完成", input);
  }
  const name = typeof input.name === "string" ? input.name.trim() : "";
  const value = typeof input.value === "string" ? input.value.trim() : "";
  if (!name || name.length > 64 || !validValue(value)) return page(records, expanded, "请填写书名和有效的到期日期，例如 2026-12-31。", input);
  if (records.some(record => !record.returnedAt && record.name === name && record.value === value)) {
    return page(records, expanded, "这条记录已经保存。", input);
  }
  if (records.filter(record => !record.returnedAt).length >= 24) return page(records, expanded, "最多保存 24 条，请先整理已有记录。", input);
  if (records.length >= 100) return page(records, expanded, "台账已满（100 条，含归还历史）。请在归还历史中选择一条并永久删除，以腾出位置。", input);
  const id = Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 9);
  const updated = [{id, name, value}, ...records];
  try { await storage.set(storageKey, updated); }
  catch (_) { return page(records, expanded, "保存失败，请重试。", input); }
  return page(updated, expanded, "已保存：" + name);
}

globalThis.luotopiaPlugin = {
  apiVersion: 3,
  async render(request, context) {
    try { return page((await context.host.storage.get(storageKey)) || [], false); }
    catch (_) { return page([], false, "读取台账失败，请点击查看已保存记录重试。"); }
  },
  async aiTool(request, context) {
    if (request.name !== "list") throw new Error("INVALID_INPUT");
    const records = (await context.host.storage.get(storageKey)) || [];
    const includeReturned = request.arguments.include_returned === true;
    const items = records
      .filter(record => includeReturned || !record.returnedAt)
      .map(record => ({
        id: record.id,
        name: record.name,
        due_date: record.value,
        status: record.returnedAt ? "已归还" : dueStatus(record.value),
        returned_at: record.returnedAt || null
      }));
    return {
      items,
      active_count: records.filter(record => !record.returnedAt).length,
      history_count: records.filter(record => record.returnedAt).length
    };
  },
  onAction(request, context) {
    if (request.actionId === "details") {
      return page(request.state.records || [], !request.state.expanded, "", request.input || {});
    }
    if (!["load", "save", "remove", "deleteHistory"].includes(request.actionId)) throw new Error("INVALID_INPUT");
    return handleAction(request, context).catch(() => page(request.state.records || [], !!request.state.expanded, "读取台账失败，请重试。", request.input || {}));
  }
};
