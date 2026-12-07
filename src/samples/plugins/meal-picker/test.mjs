import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";
const code=readFileSync(new URL("./main.js",import.meta.url),"utf8");
function boot(){const ctx={};vm.runInNewContext(code,ctx);return ctx.luotopiaPlugin;}
let plugin=boot(),saved=null;
const ctx={host:{storage:{get:async()=>saved,set:async(_,v)=>{saved=structuredClone(v);}}}};
const act=(actionId,input={},state=null)=>plugin.onAction({actionId,input,state},ctx);
const open=()=>plugin.render({},ctx);
assert.equal((await open()).view.nodes.filter(n=>n.type==="toggle"&&n.id!=="rotate").length,12);
await act("saveDraw",{bad:true});assert.equal(saved,null);
await act("save",{beef:true,egg:true,corn:true,tofu:true,rotate:true,noSuchDish:true});
assert.deepEqual(saved.picks.sort(),["beef","corn","egg","tofu"]);
for(let i=0;i<24;i++){
  const before=saved.recent.slice();await act("draw");
  assert.ok(saved.picks.includes(saved.recent[0]));assert.ok(!before.includes(saved.recent[0]));
}
plugin=boot();
assert.equal((await open()).view.title,"今天吃什么");
const edit=(await act("edit")).view.nodes;assert.equal(edit.find(n=>n.id==="egg").value,true);
assert.equal(edit.find(n=>n.id==="hotdry").value,false);
await act("finish",{hotdry:true,rotate:true});await act("draw");assert.equal(saved.recent[0],"hotdry");
// Upgrade a v1 profile, keeping its existing picks and recent draw.
delete saved.menu;
assert.equal((await open()).view.nodes.find(n=>n.id==="message").text,"芝麻热干面");
let f=await act("addDish",{hotdry:true,rotate:true});
assert.equal((await act("commit",{name:" ",price:"12"},f.state)).view.title,"添加餐品");
assert.equal((await act("commit",{name:"牛肉粉",price:"-1"},f.state)).view.title,"添加餐品");
await act("commit",{name:"牛肉粉",place:"一食堂",price:"12.50"},f.state);
const key=saved.menu.find(d=>d[1]==="牛肉粉")[0];
assert.deepEqual(saved.picks,["hotdry",key]);
f=await act("modify",{[key]:true,target:key});
await act("commit",{name:"牛杂粉",place:"二食堂",price:""},f.state);
plugin=boot();await act("draw");assert.equal((await open()).view.nodes.find(n=>n.id==="message").text,"牛杂粉");
f=await act("modify",{[key]:true,target:key});let confirm=await act("remove",{},f.state);
assert.ok(saved.menu.some(d=>d[0]===key));await act("keep",{},confirm.state);
await act("confirmRemove",{},confirm.state);
assert.ok(!saved.menu.some(d=>d[0]===key));assert.ok(!saved.recent.includes(key));assert.equal(saved.picks.length,0);
f=await act("modify",{target:"hotdry"});confirm=await act("remove",{},f.state);
await act("confirmRemove",{},confirm.state);plugin=boot();assert.ok(!(await open()).view.nodes.some(n=>n.id==="hotdry"));
console.log("Meal picker passed: migration, editing, cancellation, deletion and random choices.");
