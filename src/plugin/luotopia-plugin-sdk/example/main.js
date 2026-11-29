// @ts-check
/** @type {import('../index').LuotopiaPlugin} */
globalThis.luotopiaPlugin = {
  apiVersion: 1,
  render(request, context) {
    if (context.viewId !== 'main') throw new Error('INVALID_INPUT');
    return makeView(0);
  },
  onAction(request, context) {
    if (context.viewId !== 'main' || request.actionId !== 'increment' ||
        typeof request.state !== 'number' || !Number.isSafeInteger(request.state) ||
        request.state < 0 || request.state >= Number.MAX_SAFE_INTEGER) {
      throw new Error('INVALID_INPUT');
    }
    return makeView(request.state + 1);
  }
};

/** @param {number} count @returns {import('../index').PluginResult} */
function makeView(count) {
  return { state: count, view: { title: '校园计数', nodes: [
    { type: 'text', id: 'count', text: '已点击 ' + count + ' 次' },
    { type: 'button', id: 'increment', label: '加一', actionId: 'increment' }
  ] } };
}
