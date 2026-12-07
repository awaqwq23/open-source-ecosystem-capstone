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

// home = 统计 + 最近一期 + 按年份分组的期次目录
let r = await p.render({state:null}, ctx('home'));
assert.equal(r.view.title, '春英诗社社课');
assert.match(node(r.view, 'stats').text, /14 期/);
const latestTitle = node(r.view, 'latest-title');
assert.equal(latestTitle.text, '2026.10.23');
const homeActions = node(r.view, 'home-actions');
assert.equal(homeActions.buttons.map((b) => b.actionId).join(','), 'compose,drafts');
const catalogs = r.view.nodes.filter((item) => item.type === 'catalog');
assert.equal(catalogs.reduce((sum, cat) => sum + cat.items.length, 0), 14);
assert.equal(catalogs[0].id, 'sessions-2026');
assert.equal(catalogs[0].items[0].id, '2026-10-23');
assert.ok(catalogs.every((cat) => cat.search === false));
assert.ok(r.view.nodes.some((item) => item.id === 'year-2026' && item.style === 'subtitle'));

// 进入一期 / 最近一期
await p.onAction({actionId:'openSession',input:{},state:null,target:'2026-10-23'}, ctx('home'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'session',state:{sessionId:'2026-10-23'}}));
await p.onAction({actionId:'openLatest',input:{},state:null}, ctx('home'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'session',state:{sessionId:'2026-10-23'}}));

// session 内联选中，不产生新页面
r = await p.render({state:{sessionId:'2026-10-23',selectedNo:0}}, ctx('session'));
assert.equal(node(r.view, 'works').items.length, 34);
assert.ok(r.view.nodes.some((item) => item.type === 'catalog'));
const before = opened.length;
r = await p.onAction({actionId:'selectWork',input:{},state:{sessionId:'2026-10-23',selectedNo:0},target:'1'}, ctx('session'));
assert.equal(opened.length, before, 'selectWork 不应 openView');
assert.match(node(r.view, 'detailBody').text, /烛泪娇儿看不真/);
assert.equal(node(r.view, 'detailBody').style, 'serif');
assert.ok(node(r.view, 'detailComments').style === 'quote');
assert.equal(r.state.selectedNo, 1);
assert.ok(r.view.nodes.some((item) => item.type === 'card'));

// 切换选中 + 返回目录
r = await p.onAction({actionId:'selectWork',input:{},state:r.state,target:'2'}, ctx('session'));
assert.match(node(r.view, 'detailBody').text, /秋叶半颓黄/);
r = await p.onAction({actionId:'backToCatalog',input:{},state:r.state}, ctx('session'));
assert.ok(node(r.view, 'works'));

// 投稿
await p.onAction({actionId:'composeHere',input:{},state:r.state}, ctx('session'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'compose',state:{sessionId:'2026-10-23'}}));

// 草稿流程
r = await p.render({state:{sessionId:'2026-10-23'}}, ctx('compose'));
assert.equal(node(r.view, 'penName').value,'小英');
assert.ok(r.view.nodes.some((item) => item.type === 'card'));
r = await p.onAction({actionId:'save',input:{session:'2026-10-23',title:'秋夜试笔',penName:'小英',body:'一楼风月一楼秋。'},state:r.state}, ctx('compose'));
assert.equal(stores['drafts-v1'].length,1);
r = await p.render({state:{}}, ctx('drafts'));
const draftCatalog = node(r.view, 'drafts');
assert.equal(draftCatalog.items.length,1);
assert.equal(draftCatalog.selectedId, stores['drafts-v1'][0].id);
const shareState = r.state;
const dr = await p.onAction({actionId:'shareDraft',input:{},state:shareState}, ctx('drafts'));
assert.match(node(dr.view, 'shareText').value, /《秋夜试笔》/);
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
console.log('ALL OK — 首页分组、目录↔单篇切换、投稿与草稿确认流程');
