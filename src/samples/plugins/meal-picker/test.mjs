import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";
const code=readFileSync(new URL("./main.js",import.meta.url),"utf8");
function boot(){const ctx={};vm.runInNewContext(code,ctx);return ctx.luotopiaPlugin;}
let plugin=boot(),saved=null;
const ctx={host:{storage:{get:async()=>saved,set:async(_,v)=>{saved=structuredClone(v);}}}};
const act=(actionId,input={})=>plugin.onAction({actionId,input},ctx);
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
const before=JSON.stringify(saved);await act("save",{});assert.equal(JSON.stringify(saved),before);
console.log("Meal picker passed: simulated menu, persistence, subset-only draws, recent exclusions and edge cases.");
