"use strict";

// The bundle builder fills this array from the repository timetable snapshot.
const courses = /* TIMETABLE_SNAPSHOT */ [];
const pageSize = 12;

function page(query, offset, searched, expanded) {
  const keywords = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const matches = searched ? courses.filter(course => {
    const text = [course.id, course.name, ...course.teachers, ...course.schedule, ...course.notes].join(" ").toLowerCase();
    return keywords.every(word => text.includes(word));
  }) : [];
  const start = Math.min(offset, Math.max(0, Math.floor((matches.length - 1) / pageSize) * pageSize));
  const nodes = [
    {type: "text", id: "term", text: "2025–2026 学年第 3 学期 · 历史排课快照"},
    {type: "input", id: "query", label: "课程、班号、教师或排课关键词", value: query, maxLength: 80},
    {type: "button", id: "search", label: "查询课程", actionId: "search"}
  ];
  if (searched) {
    nodes.push({type: "text", id: "count", text: matches.length ? "共 " + matches.length + " 个教学班，第 " + (1 + start / pageSize) + " 页" : "没有匹配的教学班"});
    nodes.push({type: "list", id: "results", items: matches.slice(start, start + pageSize).map(course => ({
      id: course.id, title: course.name,
      subtitle: ["班号 " + course.id, course.teachers.join("、"), ...course.schedule, ...course.notes].filter(Boolean).join(" · ")
    }))});
    if (start > 0) nodes.push({type: "button", id: "prev", label: "上一页", actionId: "prev"});
    if (start + pageSize < matches.length) nodes.push({type: "button", id: "next", label: "下一页", actionId: "next"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "查询说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: "多个关键词用空格分开，留空查询全部。排课以对应学期的教务安排为准。"});
  return {state: {query, offset: start, searched, expanded}, view: {title: "蹭课", nodes}};
}

globalThis.luotopiaPlugin = {
  apiVersion: 1,
  render() { return page("", 0, false, false); },
  onAction({actionId, input, state}) {
    if (actionId === "details") return page(state.query, state.offset, state.searched, !state.expanded);
    if (!["search", "prev", "next"].includes(actionId)) throw new Error("INVALID_INPUT");
    const query = input.query.trim();
    let offset = 0;
    if (actionId !== "search" && query === state.query) {
      offset = Math.max(0, state.offset + (actionId === "next" ? pageSize : -pageSize));
    }
    return page(query, offset, true, state.expanded);
  }
};
