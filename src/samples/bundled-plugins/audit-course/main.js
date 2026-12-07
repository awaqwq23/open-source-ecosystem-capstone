"use strict";

// The bundle builder fills this array from the repository timetable snapshot.
const courses = /* TIMETABLE_SNAPSHOT */ [];
const pageSize = 12;
const days = "一二三四五六日";

// Source format: weeks 周 periods 节 location; commas inside rooms are preserved.
function slots(course) {
  return (course.slots || []).flatMap(slot => Array.from(slot.raw.matchAll(/(\d+(?:-\d+)?)周(\d+)(?:-(\d+))?节(.*?)(?=,\d+(?:-\d+)?周|$)/g), match => ({
    day: slot.day, weeks: match[1], first: Number(match[2]), last: Number(match[3] || match[2]),
    location: match[4].replace(/^\(,\)$/, "").trim()
  })));
}

function search(query, day, period) {
  const keywords = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
  return courses.filter(course => {
    const text = [course.id, course.name, ...course.teachers, ...course.schedule, ...course.notes].join(" ").toLowerCase();
    return keywords.every(word => text.includes(word)) && ((day === "all" && period === "all") || slots(course).some(slot =>
      (day === "all" || slot.day === Number(day)) && (period === "all" || slot.first <= Number(period) && slot.last >= Number(period))));
  });
}

function page(query, day, period, offset, searched, expanded) {
  const matches = searched ? search(query, day, period) : [];
  const start = Math.min(offset, Math.max(0, Math.floor((matches.length - 1) / pageSize) * pageSize));
  const nodes = [
    {type: "text", id: "term", text: "2025–2026 学年第 3 学期 · 历史排课快照，供参考，非当前实时课表"},
    {type: "input", id: "query", label: "课程、班号、教师或排课关键词", value: query, maxLength: 80},
    {type: "select", id: "day", label: "星期", value: day, options: [{value: "all", label: "全部星期"}, ...Array.from(days, (label, i) => ({value: String(i + 1), label: "周" + label}))]},
    {type: "select", id: "period", label: "想去的节次（非周次）", value: period, options: [{value: "all", label: "全部节次"}, ...Array.from({length: 13}, (_, i) => ({value: String(i + 1), label: "第 " + (i + 1) + " 节"}))]},
    {type: "button", id: "search", label: "查询课程", actionId: "search"}
  ];
  if (searched) {
    nodes.push({type: "text", id: "count", text: matches.length ? "共 " + matches.length + " 个教学班，第 " + (1 + start / pageSize) + " 页" : "没有匹配的教学班"});
    nodes.push({type: "list", id: "results", items: matches.slice(start, start + pageSize).map(course => {
      const parsed = slots(course);
      const schedule = parsed.length ? parsed.map(slot => "周" + days[slot.day - 1] + " · 第" + slot.weeks + "周 · 第" + slot.first + (slot.last === slot.first ? "" : "–" + slot.last) + "节 · " + (slot.location || "地点未提供")) : course.schedule;
      return {id: course.id, title: course.name,
        subtitle: ["班号 " + course.id, course.teachers.join("、"), ...schedule, ...course.notes].filter(Boolean).join(" · ")};
    })});
    if (start > 0) nodes.push({type: "button", id: "prev", label: "上一页", actionId: "prev"});
    if (start + pageSize < matches.length) nodes.push({type: "button", id: "next", label: "下一页", actionId: "next"});
  }
  nodes.push({type: "button", id: "details", label: expanded ? "收起说明" : "查询说明", actionId: "details"});
  if (expanded) nodes.push({type: "text", id: "help", text: "多个关键词用空格分开，留空查询全部。星期和节次按同一条上课安排匹配；节次范围包含所选节即可。周次单独显示，请核对是否在对应教学周。未结构化排课仅供关键词查询。历史快照不反映调停课、教室空位或旁听许可，出发前请向开课方确认。"});
  return {state: {query, day, period, offset: start, searched, expanded}, view: {title: "蹭课", nodes}};
}

globalThis.luotopiaPlugin = {
  apiVersion: 3,
  render() { return page("", "all", "all", 0, false, false); },
  aiTool(request) {
    if (request.name !== "search_courses") throw new Error("INVALID_INPUT");
    const args = request.arguments || {};
    const query = typeof args.query === "string" ? args.query.trim().slice(0, 80) : "";
    const day = args.day === undefined ? "all" : String(args.day);
    const period = args.period === undefined ? "all" : String(args.period);
    if (!/^(?:all|[1-7])$/.test(day) || !/^(?:all|[1-9]|1[0-3])$/.test(period)) throw new Error("INVALID_INPUT");
    const offset = Number.isInteger(args.offset) ? Math.max(0, Math.min(500, args.offset)) : 0;
    const limit = Number.isInteger(args.limit) ? Math.max(1, Math.min(20, args.limit)) : 12;
    const matches = search(query, day, period);
    return {
      total: matches.length,
      offset,
      items: matches.slice(offset, offset + limit).map(course => ({
        id: course.id, name: course.name, teachers: course.teachers, schedule: course.schedule, notes: course.notes
      }))
    };
  },
  onAction({actionId, input = {}, state}) {
    if (actionId === "details") return page(state.query, state.day, state.period, state.offset, state.searched, !state.expanded);
    if (!["search", "prev", "next"].includes(actionId)) throw new Error("INVALID_INPUT");
    const query = typeof input.query === "string" ? input.query.trim().slice(0, 80) : state.query;
    const day = input.day === undefined ? state.day : input.day;
    const period = input.period === undefined ? state.period : input.period;
    if (!/^(?:all|[1-7])$/.test(day) || !/^(?:all|[1-9]|1[0-3])$/.test(period)) throw new Error("INVALID_INPUT");
    let offset = 0;
    if (actionId !== "search" && query === state.query && day === state.day && period === state.period) {
      offset = Math.max(0, state.offset + (actionId === "next" ? pageSize : -pageSize));
    }
    return page(query, day, period, offset, true, state.expanded);
  }
};
