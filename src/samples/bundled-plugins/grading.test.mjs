import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

async function plugin(name, initial = [], failFirstRead = false) {
  const sandbox = vm.createContext({});
  vm.runInContext(fs.readFileSync(new URL(`./${name}/main.js`, import.meta.url), 'utf8'), sandbox);
  let stored = initial;
  let result;
  const context = {host: {storage: {get: async key => {assert.equal(key, 'records-v1'); if (failFirstRead) { failFirstRead = false; throw new Error('read failed'); } return stored;}, set: async (key, value) => {assert.equal(key, 'records-v1'); stored = value;}}}};
  result = await sandbox.luotopiaPlugin.render({state: null}, context);
  function check() {
    assert.ok(result.view.nodes.length <= 100);
    assert.ok(Buffer.byteLength(JSON.stringify(result.state)) <= 64 * 1024);
    assert.ok(Buffer.byteLength(JSON.stringify(result)) <= 256 * 1024);
    for (const node of result.view.nodes) {
      if (node.type === 'list') assert.ok(node.items.length <= 200);
      if (node.type === 'select') assert.ok(node.options.length <= 200);
      if (node.type === 'input') assert.ok(node.value.length <= node.maxLength);
    }
  }
  return {
    get result() { return result; },
    get stored() { return stored; },
    async act(actionId, overrides = {}) {
      assert.ok(result.view.nodes.some(n => n.type === 'button' && n.actionId === actionId));
      const input = Object.fromEntries(result.view.nodes.filter(n => ['input', 'select'].includes(n.type)).map(n => [n.id, n.value]));
      Object.assign(input, overrides);
      result = await sandbox.luotopiaPlugin.onAction({actionId, input, state: result.state}, context);
      check();
      return result;
    }
  };
}
const node = (p, id) => p.result.view.nodes.find(n => n.id === id);
const grades = await plugin('grading', [{id: 'old', name: '数学', value: '59.5'}]);
await grades.act('load');
for (const value of ['60', '70', '80', '90', '100']) await grades.act('save', {name: '数学', value});
await grades.act('save', {name: '英语', value: '88'});
const math = node(grades, 'averages').items.find(n => n.title === '数学');
assert.match(math.subtitle, /个人样本 6 条 · 均值 76.58/);
assert.match(math.subtitle, /<60：1 · 60～<70：1 · 70～<80：1 · 80～<90：1 · 90～100：2/);
assert.match(node(grades, 'scope').text, /本机个人/);
const before = grades.stored.length;
await grades.act('save', {name: '数学', value: '100.01'});
assert.equal(grades.stored.length, before);
await grades.act('remove', {selection: 'old'});
assert.equal(grades.stored.length, before - 1);

const full = await plugin('grading', Array.from({length: 24}, (_, i) => ({id: String(i), name: '课'.repeat(64), value: '100'})));
await full.act('load');
await full.act('save', {name: '新课程', value: '80'});
assert.equal(full.stored.length, 24);

const initial = [{id: 'old', name: '旧记录', value: '80'}];
const opened = await plugin('grading', initial);
assert.equal(node(opened, 'records').items[0].id, 'old');
const retry = await plugin('grading', initial, true);
assert.match(node(retry, 'notice').text, /读取失败/);
await retry.act('load');
assert.equal(node(retry, 'records').items[0].id, 'old');
const empty = await plugin('grading', null);
assert.equal(node(empty, 'records'), undefined);

const selectedGrade = grades.stored[1].id;
await grades.act('details', {selection: selectedGrade});
assert.equal(node(grades, 'selection').value, selectedGrade);
console.log('Grading render, read retry, applied filters, compatibility and budgets passed');
