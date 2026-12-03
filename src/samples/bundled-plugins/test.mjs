import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {execFileSync} from 'node:child_process';
import {gunzipSync} from 'node:zlib';
import {fileURLToPath} from 'node:url';
const root = path.dirname(fileURLToPath(import.meta.url));
const dirs = fs.readdirSync(root).filter(name => fs.statSync(path.join(root, name)).isDirectory());
assert.equal(dirs.length, 9);
for (const dir of dirs) {
  const source = fs.readFileSync(path.join(root, dir, 'main.js'), 'utf8');
  const manifest = JSON.parse(fs.readFileSync(path.join(root, dir, 'manifest.json'), 'utf8'));
  const context = vm.createContext({});
  vm.runInContext(source, context, {timeout: 500});
  const provider = context.luotopiaPlugin;
  const first = provider.render({state: null}, {});
  assert.equal(first.view.title, manifest.name);
  assert.equal(first.state.expanded, false);
  const next = provider.onAction({actionId: 'details', input: {}, state: first.state}, {});
  assert.equal(next.state.expanded, true);
  assert.equal(provider.onAction({actionId: 'details', input: {}, state: next.state}, {}).state.expanded, false);
  assert.throws(() => provider.onAction({actionId: 'unknown', state: {}}, {}), /INVALID_INPUT/);
}
console.log('9 independent bundled providers passed render/action checks');

// Exercise the shipped script, including the snapshot injected during packaging.
const src = path.resolve(root, '../..');
const snapshot = path.join(src, 'Luotopia-data/school-timetable/2025-2026-3.json.gz');
const {items: rows} = JSON.parse(gunzipSync(fs.readFileSync(snapshot)));
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'audit-course/manifest.json')));
const archive = path.join(src, 'Luotopia-app/assets/system_plugins', `audit-course-${manifest.version}.luoplugin`);
const script = execFileSync(process.platform === 'win32' ? 'python' : 'python3', [
  '-c', "import sys,zipfile; sys.stdout.buffer.write(zipfile.ZipFile(sys.argv[1]).read('main.js'))", archive,
], {encoding: 'utf8'});
const context = vm.createContext({});
vm.runInContext(script, context);
const audit = context.luotopiaPlugin;
function search(query) {
  let state = audit.render().state;
  const found = new Map();
  let actionId = 'search';
  let count;
  do {
    const result = audit.onAction({actionId, input: {query}, state});
    state = result.state;
    const nodes = result.view.nodes;
    count = nodes.find(n => n.id === 'count').text;
    for (const item of nodes.find(n => n.id === 'results').items) {
      assert.ok(!found.has(item.id), `Duplicate class ${item.id}`);
      found.set(item.id, item);
    }
    actionId = nodes.some(n => n.id === 'next') ? 'next' : null;
  } while (actionId);
  return {count, found};
}
const {found, count} = search('');
const classes = new Set(rows.map(r => r.jxbmc));
assert.equal(classes.size, 513);
assert.match(count, /^共 513 个教学班/);
assert.deepEqual(new Set(found.keys()), classes);
const weekdays = ['mon', 'tue', 'wen', 'thu', 'fri', 'sat', 'sun'];
for (const row of rows) {
  const item = found.get(row.jxbmc);
  assert.equal(item.title, row.kcmc);
  assert.ok(item.subtitle.includes(row.jxbmc));
  if (row.xkbz) assert.ok(item.subtitle.includes(row.xkbz));
  weekdays.forEach((key, i) => {
    if (row[key]) assert.ok(item.subtitle.includes('周' + '一二三四五六日'[i] + ' ' + row[key]));
  });
}
const coTeacher = '徐武平';
const expected = rows.filter(r => [r.jsxm, r.qtjs].some(s => s?.includes(coTeacher)));
assert.ok(expected.some(r => !r.jsxm?.includes(coTeacher)));
assert.deepEqual(new Set(search(coTeacher).found.keys()), new Set(expected.map(r => r.jxbmc)));
console.log('Packaged audit-course passed class count, pagination, schedule and co-teacher checks');
