"use strict";

const origin = "https://news.whu.edu.cn";
const feed = origin + "/wdzx/zhxw.htm";

function plainText(html) {
  const entities = {amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " "};
  return html.replace(/<[^>]*>/g, "").replace(/&(amp|lt|gt|quot|apos|nbsp);/g, (_, key) => entities[key])
    .replace(/\s+/g, " ").trim();
}

function parseArticles(html) {
  const articles = [];
  const seen = new Set();
  for (const block of html.split(/<li\b/i).slice(1)) {
    const row = block.split(/<\/li\s*>/i, 1)[0];
    const link = /<a\b[^>]*\bhref=["'](?:\.\.\/|\/)(info\/\d+\/\d+\.htm)["']/i.exec(row);
    const heading = /<h4\b[^>]*>([\s\S]*?)<\/h4>/i.exec(row);
    if (!link || !heading || seen.has(link[1])) continue;
    const title = plainText(heading[1]).slice(0, 128);
    if (!title) continue;
    const date = /<time\b[^>]*>\s*<span>(\d{2})<\/span>\s*(\d{4})\.(\d{2})\s*<\/time>/i.exec(row);
    const paragraph = /<p\b[^>]*>([\s\S]*?)<\/p>/i.exec(row);
    seen.add(link[1]);
    articles.push({title, date: date ? [date[2], date[3], date[1]].join("-") : "",
      summary: paragraph ? plainText(paragraph[1]).slice(0, 400) : "", url: origin + "/" + link[1]});
    if (articles.length === 10) break;
  }
  return articles;
}

function page(articles, message, selected = 0) {
  const nodes = [{type: "button", id: "refresh", label: "获取近期新闻", actionId: "refresh"},
    {type: "text", id: "source", text: message}];
  for (const [index, item] of articles.entries()) {
    nodes.push({type: "button", id: "news" + index, label: [item.date, item.title].filter(Boolean).join("  ").slice(0, 128),
      actionId: "news" + index});
    if (index === selected) {
      if (item.summary) nodes.push({type: "text", id: "summary", text: item.summary});
      nodes.push({type: "input", id: "articleUrl", label: "原文链接（长按复制）", value: item.url, maxLength: 256});
    }
  }
  return {state: {articles, selected}, view: {title: "校园新闻", nodes}};
}

globalThis.luotopiaPlugin = {
  apiVersion: 1,
  render() { return page([], "来源：武汉大学新闻网 · 综合新闻"); },
  async onAction({actionId, state}, {host}) {
    if (actionId === "refresh") {
      try {
        const response = await host.http.request({url: feed, method: "GET"});
        if (response.status === 200) {
          const articles = parseArticles(response.body);
          if (articles.length) return page(articles, "武汉大学新闻网 · 综合新闻");
        }
      } catch (_) {
        // Keep the previous list available when offline or permission is denied.
      }
      return page(state.articles, "暂时无法获取新闻，请稍后重试。", state.selected);
    }
    const index = state.articles.findIndex((_, i) => actionId === "news" + i);
    if (index < 0) throw new Error("INVALID_INPUT");
    return page(state.articles, "武汉大学新闻网 · 综合新闻", index);
  }
};
