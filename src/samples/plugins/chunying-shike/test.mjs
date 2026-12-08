import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {fileURLToPath} from 'node:url';
const src = fs.readFileSync(
  path.join(path.dirname(fileURLToPath(import.meta.url)), 'main.js'),
  'utf8',
);
const stores = {};
const opened = [];
const ctx = (viewId) => ({viewId, locale:'zh', theme:'dark', config:{penName:'小英'}, host:{
  storage:{get:async k=>(k in stores?stores[k]:null), set:async(k,v)=>{stores[k]=JSON.parse(JSON.stringify(v));}, remove:async k=>{delete stores[k];}},
  openView:async(viewId,state)=>{opened.push({viewId,state});},
  log:()=>{}}});
const sb = {}; vm.createContext(sb); vm.runInContext(src, sb, {timeout: 1000});
const p = sb.luotopiaPlugin;

function allNodes(view) {
  const out = [];
  const walk = (nodes) => {
    for (const node of nodes) {
      out.push(node);
      if (node.type === 'card') walk(node.children);
    }
  };
  walk(view.nodes);
  return out;
}
const node = (view, id) => allNodes(view).find((item) => item.id === id);

assert.equal(p.apiVersion, 4);

// home = 卷首统计 + 最近一期 + 按年份分组的期次目录
let r = await p.render({state:null}, ctx('home'));
assert.equal(r.view.title, '春英诗社社课');
assert.equal(r.view.appearance, 'paper');
assert.equal(r.view.entrance, 'fade');
assert.equal(r.view.maxWidth, 560);
const stats = node(r.view, 'stats');
assert.equal(stats.type, 'stats');
assert.equal(stats.items[0].label, '期次');
assert.equal(stats.items[0].value, '14');
const latest = node(r.view, 'latest');
assert.equal(latest.type, 'hero');
assert.equal(latest.title, '2026.10.23');
assert.equal(latest.style, 'paper');
assert.equal(latest.actions, undefined);
assert.equal(
  r.view.tabs.map((tab) => tab.label).join(','),
  '社课,存稿',
);
const catalogs = r.view.nodes.filter((item) => item.type === 'catalog');
assert.equal(catalogs.reduce((sum, cat) => sum + cat.items.length, 0), 14);
assert.equal(catalogs[0].id, 'sessions-2026');
assert.equal(catalogs[0].items[0].id, '2026-10-23');
assert.ok(catalogs.every((cat) => cat.search === false));
assert.ok(catalogs.every((cat) => cat.variant === 'editorial'));
assert.ok(
  r.view.nodes.some((item) => item.id === 'year-2026' && item.type === 'section'),
);

// 进入一期（卷首不再有按钮，统一从年份目录进入）
await p.onAction({actionId:'openSession',input:{},state:null,target:'2026-10-23'}, ctx('home'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'session',state:{sessionId:'2026-10-23'}}));

// session 内联选中，不产生新页面；单篇为衬线阅读 + 批注
r = await p.render({state:{sessionId:'2026-10-23',selectedNo:0}}, ctx('session'));
const works = node(r.view, 'works');
assert.equal(works.items.length, 34);
assert.equal(works.variant, 'editorial');
const before = opened.length;
r = await p.onAction({actionId:'selectWork',input:{},state:{sessionId:'2026-10-23',selectedNo:0},target:'1'}, ctx('session'));
assert.equal(opened.length, before, 'selectWork 不应 openView');
assert.match(node(r.view, 'detailBody').text, /烛泪娇儿看不真/);
assert.equal(node(r.view, 'detailBody').style, 'serif');
assert.equal(node(r.view, 'detailBody').selectable, true);
assert.equal(node(r.view, 'detailTitle').style, 'serifTitle');
assert.equal(node(r.view, 'detailComments').style, 'quote');
assert.match(node(r.view, 'progress').text, /第 1 \/ 34 首/);
assert.equal(r.state.selectedNo, 1);

// 上一首/下一首
const next = await p.onAction({actionId:'nextWork',input:{},state:r.state}, ctx('session'));
assert.equal(next.state.selectedNo, 2);
assert.match(node(next.view, 'detailBody').text, /秋叶半颓黄/);
const previous = await p.onAction({actionId:'prevWork',input:{},state:next.state}, ctx('session'));
assert.equal(previous.state.selectedNo, 1);
const firstPrev = await p.onAction({actionId:'prevWork',input:{},state:r.state}, ctx('session'));
assert.equal(firstPrev.state.selectedNo, 1, '第一首的上一首保持不动');

// 返回目录
r = await p.onAction({actionId:'backToCatalog',input:{},state:next.state}, ctx('session'));
assert.ok(node(r.view, 'works'));

// 投稿固定到本期社课 2026.12.12
await p.onAction({actionId:'composeHere',input:{},state:r.state}, ctx('session'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'compose',state:{sessionId:'2026-12-12'}}));

// 草稿流程：稿笺顶部展示本期主题与《生查子》格律
r = await p.render({state:{sessionId:'2026-10-23'}}, ctx('compose'));
assert.equal(node(r.view, 'penName').value,'小英');
assert.ok(r.view.nodes.some((item) => item.type === 'card'));
assert.equal(node(r.view, 'session'), undefined, '投稿期次不再提供下拉');
assert.match(node(r.view, 'sessionFixed').text, /2026\.12\.12/);
assert.match(node(r.view, 'brief-theme').text, /野生狗奶（永恒）/);
assert.match(node(r.view, 'brief-genre').text, /生查子/);
assert.match(node(r.view, 'brief-pattern').text, /中仄仄平平，中仄平平仄（韵）/);
assert.match(node(r.view, 'brief-note').text, /孙光宪/);
r = await p.onAction({actionId:'save',input:{session:'2026-10-23',title:'秋夜试笔',penName:'小英',body:'一楼风月一楼秋。'},state:r.state}, ctx('compose'));
assert.equal(stores['drafts-v1'].length,1);
assert.equal(stores['drafts-v1'][0].sessionId, '2026-12-12');
r = await p.render({state:{}}, ctx('drafts'));
assert.equal(
  r.view.tabs.map((tab) => tab.viewId).join(','),
  'home,drafts',
);
const draftCatalog = node(r.view, 'drafts');
assert.equal(draftCatalog.items.length,1);
assert.equal(draftCatalog.selectedId, stores['drafts-v1'][0].id);
assert.equal(draftCatalog.variant, 'editorial');
const shareState = r.state;
const dr = await p.onAction({actionId:'shareDraft',input:{},state:shareState}, ctx('drafts'));
assert.match(node(dr.view, 'shareText').text, /《秋夜试笔》/);
assert.match(node(dr.view, 'shareText').text, /2026\.12\.12/);
const copyButton = allNodes(dr.view).find(
  (item) => item.type === 'button' && item.id === 'copyShare',
);
assert.ok(copyButton, '投稿文本应提供一键复制');
assert.match(copyButton.copyText, /《秋夜试笔》/);
const confirm = await p.onAction({actionId:'remove',input:{},state:shareState}, ctx('drafts'));
assert.equal(stores['drafts-v1'].length,1, '第一次删除只进入确认');
const confirmActions = node(confirm.view, 'draft-actions');
assert.ok(confirmActions.buttons.some((b) => b.actionId === 'removeConfirm'));
assert.ok(confirmActions.buttons.some((b) => b.actionId === 'cancelRemove'));
await p.onAction({actionId:'removeConfirm',input:{},state:confirm.state}, ctx('drafts'));
assert.equal(stores['drafts-v1'].length,0);

// 未知 action
let threw=false; try { await p.onAction({actionId:'nope',input:{},state:{}}, ctx('home')); } catch(_) { threw=true; }
assert.equal(threw,true);
console.log('ALL OK — 卷首、目录↔单篇、上一首/下一首、稿笺复制与存稿确认流程');
