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

const materials = await plugin('study-materials', [{id: 'old', name: '旧笔记', value: 'https://example.com/old'}]);
await materials.act('load');
assert.match(node(materials, 'records').items[0].subtitle, /未分类/);
await materials.act('save', {course: '数学', name: '期末复习', value: 'https://example.com/math'});
await materials.act('save', {course: '英语', name: '期末复习', value: 'https://example.com/english'});
await materials.act('search', {courseFilter: '数学', query: '期末'});
assert.equal(node(materials, 'records').items.length, 1);
await materials.act('share');
assert.equal(node(materials, 'shareText').value, '数学 · 期末复习\nhttps://example.com/math');
await materials.act('details', {courseFilter: '英语', query: '未提交'});
assert.match(node(materials, 'shareText').value, /数学/);
assert.equal(node(materials, 'records').items.length, 1);
await materials.act('share');
assert.match(node(materials, 'shareText').value, /数学/);
assert.equal(node(materials, 'selection').value, materials.stored.find(r => r.course === '数学').id);
await materials.act('search', {courseFilter: '未分类', query: 'OLD'});
assert.equal(node(materials, 'shareText'), undefined);
await materials.act('share');
assert.equal(node(materials, 'shareText').value, '旧笔记\nhttps://example.com/old');
await materials.act('search', {query: '不存在', courseFilter: ''});
assert.equal(node(materials, 'records'), undefined);
assert.equal(materials.stored.length, 3);
await materials.act('search', {query: '', courseFilter: ''});
await materials.act('remove', {selection: 'old'});
assert.equal(materials.stored.length, 2);
for (const name of ['grading', 'study-materials']) {
  const full = await plugin(name, Array.from({length: 24}, (_, i) => ({id: String(i), name: '课'.repeat(64), value: name === 'grading' ? '100' : 'https://example.com/' + 'a'.repeat(230), ...(name === 'study-materials' ? {course: '课'.repeat(64)} : {})})));
  await full.act('load');
  if (name === 'study-materials') await full.act('share');
  await full.act('save', {name: '新课程', value: name === 'grading' ? '80' : 'https://example.com/new'});
  assert.equal(full.stored.length, 24);
}


for (const name of ['grading', 'study-materials']) {
  const initial = [{id: 'old', name: '旧记录', value: name === 'grading' ? '80' : 'https://example.com/old'}];
  const opened = await plugin(name, initial);
  assert.equal(node(opened, 'records').items[0].id, 'old');
  const retry = await plugin(name, initial, true);
  assert.match(node(retry, 'notice').text, /读取失败/);
  await retry.act('load');
  assert.equal(node(retry, 'records').items[0].id, 'old');
  const empty = await plugin(name, null);
  assert.equal(node(empty, 'records'), undefined);
}

const selectedGrade = grades.stored[1].id;
await grades.act('details', {selection: selectedGrade});
assert.equal(node(grades, 'selection').value, selectedGrade);
console.log('Grading/materials render, read retry, applied filters, sharing, compatibility and budgets passed');
