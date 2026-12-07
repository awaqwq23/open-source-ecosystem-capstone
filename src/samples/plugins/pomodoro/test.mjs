import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const code=fs.readFileSync(new URL('./main.js',import.meta.url),'utf8');
let now=new Date(2026,11,1,23,40).getTime();
class Clock extends Date{static now(){return now;}}
function boot(){const s={Date:Clock};vm.runInNewContext(code,s);return s.luotopiaPlugin;}
let saved=null,p=boot();
const ctx={viewId:'main',config:{targetMinutes:120},host:{storage:{get:async()=>structuredClone(saved),set:async(_,v)=>{saved=structuredClone(v);}}}};
const act=id=>p.onAction({actionId:id,input:{},state:null},ctx);
const open=()=>p.render({state:null},ctx);
const field=(r,id)=>r.view.nodes.find(n=>n.id===id)?.text;
assert.equal(field(await open(),'clock'),'25:00');await act('start');now+=60000;
assert.equal(field(await act('pause'),'clock'),'24:00');p=boot();now+=60000;
assert.equal(field(await open(),'clock'),'24:00');await act('resume');now+=24*60000;
assert.match(field(await open(),'stats'),/1 轮 · 专注 25/);await act('sync');await act('sync');assert.equal(saved.count,1);
for(let i=0;i<3;i++){await act('skip');await act('start');now+=25*60000;await act('sync');}
assert.equal(saved.next,'longBreak');await act('start');assert.equal(saved.session.minutes,15);
now+=15*60000;await act('sync');assert.equal(saved.count,4);assert.equal(saved.next,'focus');
await act('start');await act('reset');assert.equal(saved.count,4);assert.equal(saved.session,null);
console.log('Pomodoro: pause, relaunch, elapsed time, idempotent settlement, long breaks and cancellation passed.');
