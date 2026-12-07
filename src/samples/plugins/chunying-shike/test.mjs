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

// home = 历期目录 + 入口
let r = await p.render({state:null}, ctx('home'));
const cat = r.view.nodes.find(n=>n.id==='sessions');
assert.ok(cat && cat.items.length===14);
assert.equal(cat.items[0].id,'2026-10-23');
console.log('home catalog:', cat.items.length, '; buttons:', r.view.nodes.filter(n=>n.type==='button').map(b=>b.label).join(','));

// 进入一期
await p.onAction({actionId:'openSession',input:{},state:null,target:'2026-10-23'}, ctx('home'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'session',state:{sessionId:'2026-10-23'}}));

// session 内联选中，不产生新页面
r = await p.render({state:{sessionId:'2026-10-23',selectedNo:0}}, ctx('session'));
assert.equal(r.view.nodes.find(n=>n.id==='works').items.length, 34);
const before = opened.length;
r = await p.onAction({actionId:'selectWork',input:{},state:{sessionId:'2026-10-23',selectedNo:0},target:'1'}, ctx('session'));
assert.equal(opened.length, before, 'selectWork 不应 openView');
assert.match(r.view.nodes.find(n=>n.id==='detailBody').text, /烛泪娇儿看不真/);
assert.equal(r.state.selectedNo, 1);

// 切换选中
r = await p.onAction({actionId:'selectWork',input:{},state:r.state,target:'2'}, ctx('session'));
assert.match(r.view.nodes.find(n=>n.id==='detailBody').text, /秋叶半颓黄/);

// 投稿
await p.onAction({actionId:'composeHere',input:{},state:r.state}, ctx('session'));
assert.equal(JSON.stringify(opened.pop()), JSON.stringify({viewId:'compose',state:{sessionId:'2026-10-23'}}));

// 草稿流程
r = await p.render({state:{sessionId:'2026-10-23'}}, ctx('compose'));
assert.equal(r.view.nodes.find(n=>n.id==='penName').value,'小英');
r = await p.onAction({actionId:'save',input:{session:'2026-10-23',title:'秋夜试笔',penName:'小英',body:'一楼风月一楼秋。'},state:r.state}, ctx('compose'));
assert.equal(stores['drafts-v1'].length,1);
r = await p.render({state:{}}, ctx('drafts'));
assert.equal(r.view.nodes.find(n=>n.id==='drafts').items.length,1);
const dr = await p.onAction({actionId:'shareDraft',input:{selection:stores['drafts-v1'][0].id},state:r.state}, ctx('drafts'));
assert.match(dr.view.nodes.find(n=>n.id==='shareText').value, /《秋夜试笔》/);
await p.onAction({actionId:'remove',input:{selection:stores['drafts-v1'][0].id},state:r.state}, ctx('drafts'));
assert.equal(stores['drafts-v1'].length,0);

// 未知 action
let threw=false; try { await p.onAction({actionId:'nope',input:{},state:{}}, ctx('home')); } catch(_) { threw=true; }
assert.equal(threw,true);
console.log('ALL OK — 导航层级最多 2 次 openView（home→session→compose）');
