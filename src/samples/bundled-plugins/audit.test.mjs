import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {dirname, join} from 'node:path';
import {execFileSync} from 'node:child_process';
import vm from 'node:vm';

const root = dirname(fileURLToPath(import.meta.url));
const source = readFileSync(join(root, 'audit-course/main.js'), 'utf8');
function load(courses) {
  const context = vm.createContext({});
  vm.runInContext(source.replace('/* TIMETABLE_SNAPSHOT */ []', JSON.stringify(courses)), context);
  return context.luotopiaPlugin;
}
const course = (id, slots, name = '测试课程') => ({id, name, teachers:['张老师'], schedule:[], notes:[], slots});
const plugin = load([
  course('a', [{day:1, raw:'1-2周3-5节A309(120,多媒体),1周8-9节(,)'}]),
  course('b', [{day:2, raw:'3周1-2节B教室'}]),
  course('c', [{day:1, raw:'1周1-2节A'}, {day:2, raw:'1周6-8节B'}]),
  ...Array.from({length:14}, (_,i) => course('p'+i, [], '分页课'))
]);
const initial = plugin.render();
for (const node of initial.view.nodes.filter(n => n.type === 'select')) {
  assert.equal(node.value, 'all');
  assert.ok(node.options.every(option => typeof option.value === 'string' && option.value.trim().length > 0));
}

const search = (input, state = initial.state, actionId = 'search') => plugin.onAction({actionId,input,state});
const items = page => page.view.nodes.find(n => n.id === 'results').items;
let page = search({query:'',day:'1',period:'4'});
assert.equal(items(page).length, 1);
assert.equal(items(page)[0].id, 'a');
assert.match(items(page)[0].subtitle, /第1-2周 · 第3–5节 · A309\(120,多媒体\)/);
assert.match(items(page)[0].subtitle, /第8–9节 · 地点未提供/);
assert.equal(items(search({query:'',day:'1',period:'3'})).length, 1);
assert.equal(items(search({query:'',day:'1',period:'5'})).length, 1);
assert.equal(items(search({query:'',day:'1',period:'6'})).length, 0); // Same meeting must match both filters.
assert.equal(items(search({query:'',day:'2',period:'3'})).length, 0); // Week 3 is not period 3.
assert.equal(items(search({query:'测试 张老师',day:'all',period:'all'})).length, 3);
assert.equal(items(search({query:'测试 张老师'})).length, 3); // Older callers may omit filters.
assert.throws(() => search({day:'',period:'all'}), /INVALID_INPUT/);
page = search({query:'分页课',day:'all',period:'all'});
assert.equal(items(page).length, 12);
page = search({query:'分页课',day:'all',period:'all'}, page.state, 'next');
assert.equal(items(page).length, 2);
page = search({query:'测试',day:'1',period:'4'}, page.state, 'next');
assert.equal(page.state.offset, 0);
assert.equal(items(page).length, 1);
assert.throws(() => search({day:'8',period:'all'}), /INVALID_INPUT/);
assert.throws(() => search({day:'all',period:'14'}), /INVALID_INPUT/);
const manifest = JSON.parse(readFileSync(join(root, 'audit-course/manifest.json'), 'utf8'));
const archive = join(root, '../../Luotopia-app/assets/system_plugins', `audit-course-${manifest.version}.luoplugin`);
const packaged = JSON.parse(execFileSync(process.platform === 'win32' ? 'python' : 'python3', [
  '-c', "import sys,zipfile,json,os; z=zipfile.ZipFile(sys.argv[1]); print(json.dumps({'script':z.read('main.js').decode('utf8'),'files':{i.filename:i.file_size for i in z.infolist()},'packageBytes':os.path.getsize(sys.argv[1])}))", archive,
], {encoding: 'utf8', maxBuffer: 8 * 1024 * 1024}));
assert.deepEqual(Object.keys(packaged.files).sort(), ['LICENSE.txt', 'main.js', 'manifest.json']);
assert.ok(packaged.packageBytes <= 5 * 1024 * 1024);
assert.ok(packaged.files['main.js'] <= 2 * 1024 * 1024);
assert.ok(packaged.files['manifest.json'] <= 64 * 1024);
assert.ok(packaged.files['LICENSE.txt'] <= 1024 * 1024);
assert.ok(Object.values(packaged.files).reduce((sum, size) => sum + size, 0) <= 10 * 1024 * 1024);
const context = vm.createContext({});
vm.runInContext(packaged.script, context);
const actual = context.luotopiaPlugin;
const result = actual.onAction({actionId:'search', input:{query:'',day:'1',period:'3'}, state:actual.render().state});
assert.ok(items(result).length > 0);
assert.match(result.view.nodes[0].text, /历史.*非当前实时/);
console.log('audit-course: filters, week/period separation, formatting, pagination and packaged snapshot passed', packaged.files, packaged.packageBytes);
