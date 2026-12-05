import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source = fs.readFileSync(new URL('./library/main.js', import.meta.url), 'utf8');
process.env.TZ = 'Asia/Shanghai';
const fixed = new Date('2026-12-05T16:30:00Z');
class Clock extends Date { constructor(...args) { super(...(args.length ? args : [fixed])); } static now() { return fixed.getTime(); } }
const ctx = vm.createContext({Date: Clock});
vm.runInContext(source, ctx);
const plugin = ctx.luotopiaPlugin;
let data = [{id:'old',name:'旧书',value:'2026-12-05'}, {id:'today',name:'今天',value:'2026-12-06'}, {id:'soon',name:'临期',value:'2026-12-09'}, {id:'later',name:'以后',value:'2026-12-10'}];
let fail = false;
const host = {storage:{get:async () => structuredClone(data),set:async (key,value) => { if (fail) throw Error('disk'); assert.ok(Buffer.byteLength(JSON.stringify(value)) < 65536); data = structuredClone(value); }}};
let initialLoad = await plugin.render({state:null},{host});
assert.match(JSON.stringify(initialLoad.view),/旧书/);
assert.match(JSON.stringify(initialLoad.view),/今日到期/);
assert.equal(data.length,4);
let state = initialLoad.state;
async function action(actionId,input={}) { const result=await plugin.onAction({actionId,input,state},{host}); state=result.state; return result; }
const text = result => JSON.stringify(result.view);
let result = await action('load');
assert.match(text(result), /逾期/);
assert.match(text(result), /今日到期/);
assert.match(text(result), /3 天内到期/);
assert.match(text(result), /本机手动台账/);
assert.equal(data.length,4);
result=await action('remove',{selection:'old'});
assert.equal(data.length,4);
assert.equal(data[0].returnedAt,'2026-12-06');
assert.match(text(result),/归还历史/);
assert.match(text(result),/旧书/);
await action('save',{name:'旧书',value:'2026-12-05'});
assert.equal(data.length,5);
await action('save',{name:'旧书',value:'2026-12-05'});
assert.equal(data.length,5);
await action('save',{name:'x',value:'2026-02-30'});
assert.equal(data.length,5);
await action('save',{name:'x'.repeat(65),value:'2026-12-31'});
assert.equal(data.length,5);
await action('save',{});
assert.equal(data.length,5);
fail=true;
result=await action('remove',{selection:'today'});
assert.match(text(result),/保存失败/);
assert.equal(data.find(record => record.id === 'today').returnedAt,undefined);
console.log('Library local dates, legacy preservation, return history, validation and storage failure passed');

fail=false;
const base = {name:'书'.repeat(64),value:'2026-12-31'};
data = Array.from({length:24}, (_,i) => ({...base,id:'active'+i}));
result = await action('save',{name:'新书',value:'2026-12-31'});
assert.match(text(result),/24 条/);
assert.equal(data.length,24);
data = Array.from({length:100}, (_,i) => ({...base,id:'history'+i,returnedAt:'2026-12-01'}));
result = await action('save',{name:'新书',value:'2026-12-31'});
assert.match(text(result),/台账已满/);
assert.equal(data.length,100);
assert.ok(Buffer.byteLength(JSON.stringify(result.state)) < 65536);
assert.ok(Buffer.byteLength(JSON.stringify(result)) < 262144);
assert.ok(result.view.nodes.length <= 100);
assert.ok(result.view.nodes.filter(n => n.type === 'list').every(n => n.items.length <= 200));
const initial = await plugin.render({state:null},{host});
const details = plugin.onAction({actionId:'details',input:{},state:initial.state},{});
assert.equal(details.state.expanded,true);
assert.throws(() => plugin.onAction({actionId:'unknown',state:{}},{}),/INVALID_INPUT/);
console.log('Library limits and legacy synchronous details/unknown actions passed');

const readFailure = await plugin.onAction({actionId:'load',input:{},state},{host:{storage:{get:async () => {throw Error('disk');}}}});
assert.match(text(readFailure),/读取台账失败/);
console.log('Library read failure passed');

// Full ledger remains usable: delete only a selected returned row, then save again.
data = Array.from({length:100}, (_,i) => ({...base,id:'history'+i,returnedAt:'2026-12-01'}));
await action('load');
result = await action('deleteHistory',{historySelection:'history0'});
assert.equal(data.length,99);
assert.ok(!data.some(record => record.id === 'history0'));
assert.match(text(result),/已永久删除/);
result = await action('deleteHistory',{historySelection:'history0'});
assert.match(text(result),/已更新/);
assert.equal(data.length,99);
await action('save',{name:'新借阅',value:'2026-12-31'});
assert.equal(data.length,100);
const activeId = data.find(record => !record.returnedAt).id;
result = await action('deleteHistory',{historySelection:activeId});
assert.match(text(result),/已更新/);
assert.equal(data.length,100);
fail=true;
result = await action('deleteHistory',{historySelection:'history1'});
assert.match(text(result),/保存失败/);
assert.equal(data.length,100);
fail=false;
// 64 CJK code units maximize UTF-8 book-name bytes; IDs match generated ID lengths.
data = Array.from({length:99}, (_,i) => ({...base,id:'12345678-' + String(i).padStart(7,'0'),returnedAt:'2026-12-01'}));
result = await action('save',{name:base.name,value:base.value});
assert.equal(data.length,100);
assert.ok(Buffer.byteLength(JSON.stringify(data)) < 65536);
assert.ok(Buffer.byteLength(JSON.stringify(result.state)) < 65536);
assert.ok(Buffer.byteLength(JSON.stringify(result)) < 262144);
for (const node of result.view.nodes) {
  if (node.type === 'select') {
    assert.ok(node.options.length <= 100);
    assert.ok(node.options.every(option => option.label.length <= 128));
  }
}
console.log('Library selected history deletion, stale/active selection rejection, full-ledger reuse and 64KiB storage/state limits passed');

result = await plugin.render({state:null},{host});
assert.match(text(result),/归还历史/);
const historySelection = result.view.nodes.find(node => node.id === 'historySelection');
assert.equal(historySelection.value,'choose-history');
const beforeDelete = JSON.stringify(data);
await action('deleteHistory',{historySelection:historySelection.value});
assert.equal(JSON.stringify(data),beforeDelete);
await action('deleteHistory',{});
assert.equal(JSON.stringify(data),beforeDelete);
const firstReadFailure = await plugin.render({state:null},{host:{storage:{get:async () => {throw Error('disk');}}}});
assert.match(text(firstReadFailure),/重试/);
assert.ok(firstReadFailure.view.nodes.some(node => node.actionId === 'load'));
state=firstReadFailure.state;
result=await action('load');
assert.match(text(result),/归还历史/);
console.log('Library initial storage load, legacy dates/history, retry and explicit deletion selection passed');
