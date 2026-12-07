import './main.js';

const minutes = process.argv[2] ?? '30,45';
const result = globalThis.luotopiaPlugin.onAction(
  { actionId: 'sum', input: { minutes }, state: null },
  { viewId: 'main', config: { targetMinutes: 120 } }
);
console.log(result.view.nodes.find(node => node.id === 'result').text);
