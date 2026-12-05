import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";

const context = vm.createContext({});
vm.runInContext(readFileSync(new URL("./campus-news/main.js", import.meta.url), "utf8"), context);
const plugin = context.luotopiaPlugin;
const initial = plugin.render();
const row = (href, title) => '<li><a href="' + href + '"><time><span>02</span>2026.12</time><h4><span>' + title +
  '</span></h4><p>示例摘要</p></a></li>';
const html = row("../info/1013/1.htm", "第一条 &amp; 新闻") + row("../info/1013/1.htm", "重复") +
  row("https://example.org/info/1013/0.htm", "外部链接") + row("/info/1013/2.htm", "第二条新闻");
async function refresh(response, state = initial.state) {
  return plugin.onAction({actionId: "refresh", state}, {host: {http: {request: async request => {
    assert.equal(request.url, "https://news.whu.edu.cn/wdzx/zhxw.htm");
    assert.equal(request.method, "GET");
    if (response instanceof Error) throw response;
    return response;
  }}}});
}
const loaded = await refresh({status: 200, body: html});
assert.equal(loaded.state.articles.length, 2);
assert.equal(loaded.state.articles[0].title, "第一条 & 新闻");
assert.equal(loaded.state.articles[0].date, "2026-12-02");
const next = await plugin.onAction({actionId: "news1", state: loaded.state}, {});
assert.equal(next.view.nodes.find(n => n.id === "articleUrl").value, "https://news.whu.edu.cn/info/1013/2.htm");
for (const failed of [new Error("offline"), {status: 503}, {status: 200, body: "<p>维护中</p>"}]) {
  const result = await refresh(failed, next.state);
  assert.equal(result.state.selected, 1);
  assert.equal(result.state.articles.length, 2);
  assert.match(result.view.nodes.find(n => n.id === "source").text, /重试/);
}
await assert.rejects(plugin.onAction({actionId: "news9", state: loaded.state}, {}), /INVALID_INPUT/);
console.log("Campus news passed headline, article, parsing and retry checks");
