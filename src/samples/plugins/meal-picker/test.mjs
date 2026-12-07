import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";

const code = readFileSync(new URL("./main.js", import.meta.url), "utf8");
const manifest = JSON.parse(
  readFileSync(new URL("./manifest.json", import.meta.url), "utf8"),
);
const dataset = JSON.parse(
  readFileSync(new URL("./merchants.json", import.meta.url), "utf8"),
);
const expectedCount = dataset.count;
const imageCount = dataset.pois.filter((poi) => poi.image).length;

function boot() {
  const sandbox = {};
  vm.runInNewContext(code, sandbox);
  return sandbox.luotopiaPlugin;
}

function context(viewId, options = {}) {
  const opened = options.opened ?? [];
  return {
    opened,
    context: {
      viewId,
      locale: "zh",
      theme: "light",
      config: {},
      opened,
      host: {
        location: {
          get: async () => options.location === undefined
            ? {latitude: 30.539, longitude: 114.362}
            : options.location,
        },
        openView: async (id, state) => {
          opened.push(state === undefined ? {id} : {id, state});
        },
        storage: {
          get: async () => null,
          set: async () => {},
          remove: async () => {},
        },
      },
    },
  };
}

const plugin = boot();
assert.equal(plugin.apiVersion, 2);
assert.equal(manifest.apiVersion, 2);
assert.deepEqual(manifest.permissions, ["location.read", "network.https"]);
assert.deepEqual(manifest.networkHosts, ["map.baidu.com"]);
assert.deepEqual(manifest.views, ["home", "list", "detail"]);
assert.ok(expectedCount >= 400, "the real dataset should be broad");

const node = (view, id) => view.nodes.find((item) => item.id === id);

// Home: real map node with every merchant and the current position.
{
  const {context: ctx} = context("home");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.title, "今天吃什么");
  assert.equal(result.view.layout, "fill");
  const map = node(result.view, "campus-map");
  assert.equal(map.type, "map");
  assert.equal(map.markers.length, expectedCount + 1);
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 1);
  assert.ok(map.markers.some((marker) => marker.id === "current-position"));
  assert.ok(imageCount >= 100, "the dataset should include real venue images");
  assert.equal(
    map.markers.filter((marker) => marker.image).length,
    imageCount,
  );
  assert.ok(map.markers.every((marker) => !marker.image || marker.image.startsWith("https://map.baidu.com/")));
  const actions = node(result.view, "home-actions");
  assert.equal(
    actions.buttons.map((button) => button.actionId).join(","),
    "draw,openList",
  );
  const homeSize = JSON.stringify(result.view).length;
  assert.ok(homeSize < 1024 * 1024, "home view must fit the host budget");

  // Drawing never repeats the previous winner, and the callout matches it.
  let state = result.state;
  let previous = null;
  for (let i = 0; i < 30; i++) {
    const drawn = await plugin.onAction({actionId: "draw", input: {}, state}, ctx);
    const drawnMap = node(drawn.view, "campus-map");
    assert.equal(drawnMap.spotlight.candidates.length, expectedCount);
    assert.equal(drawnMap.spotlight.selected, drawnMap.callout.markerId);
    assert.ok(drawnMap.spotlight.candidates.includes(drawnMap.spotlight.selected));
    assert.equal(drawnMap.callout.style, "comic");
    assert.ok(drawnMap.callout.lines.length >= 2);
    assert.ok(drawnMap.callout.lines.every((line) => line.length <= 120));
    if (previous) assert.notEqual(drawnMap.spotlight.selected, previous);
    previous = drawnMap.spotlight.selected;
    state = drawn.state;
  }

  const listOpen = await plugin.onAction(
    {actionId: "openList", input: {}, state},
    ctx,
  );
  assert.equal(listOpen.view.title, "今天吃什么");
  assert.equal(JSON.stringify(ctx.opened), JSON.stringify([{id: "list"}]));
}

// Far from WHU: the blue location marker is omitted.
{
  const {context: ctx} = context("home", {
    location: {latitude: 39.9042, longitude: 116.4074},
  });
  const result = await plugin.render({state: null}, ctx);
  const map = node(result.view, "campus-map");
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 0);
}

// Location denied or unavailable: still renders, no user marker.
{
  const {context: ctx} = context("home", {location: null});
  const result = await plugin.render({state: null}, ctx);
  const map = node(result.view, "campus-map");
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 0);
}

// List: catalog with search, facets and tappable rows.
{
  const {context: ctx} = context("list");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.layout, "fill");
  const catalog = node(result.view, "merchant-catalog");
  assert.equal(catalog.type, "catalog");
  assert.equal(catalog.items.length, expectedCount);
  assert.ok(catalog.caption.includes(String(expectedCount)));
  assert.ok(catalog.items.every((item) => item.actionId === "openMerchant"));
  assert.ok(catalog.items.every((item) => item.facets.area && item.facets.kind));
  assert.equal(catalog.filters.map((facet) => facet.id).join(","), "area,kind");
  assert.ok(
    catalog.items.every(
      (item) => item.meta.includes("分") || item.meta.includes("暂无评分"),
    ),
  );
  assert.equal(catalog.items.filter((item) => item.image).length, imageCount);
  const listSize = JSON.stringify(result.view).length;
  assert.ok(listSize < 1024 * 1024, "list view must fit the host budget");

  const open = await plugin.onAction(
    {actionId: "openMerchant", input: {}, state: null, target: catalog.items[0].id},
    ctx,
  );
  assert.equal(open.view.title, "商家列表");
  assert.equal(
    JSON.stringify(ctx.opened),
    JSON.stringify([{id: "detail", state: {id: catalog.items[0].id}}]),
  );
}

// Detail: merchant info, small focused map, and the map shortcut.
{
  const target = dataset.pois.find((poi) => poi.image) ?? dataset.pois[0];
  const {context: ctx} = context("detail");
  const result = await plugin.render({state: {id: target.id}}, ctx);
  assert.equal(result.view.title, target.name.slice(0, 64));
  const map = node(result.view, "detail-map");
  assert.equal(map.type, "map");
  assert.equal(map.focus, target.id);
  assert.equal(map.callout.markerId, target.id);
  assert.equal(map.markers[0].image, target.image || undefined);
  assert.ok(result.view.nodes.some((item) => item.text?.includes("地址：")));
  assert.ok(result.view.nodes.some((item) => item.text?.includes("数据来源：")));
  const action = node(result.view, "detail-actions");
  assert.equal(action.buttons[0].actionId, "showOnMap");

  const back = await plugin.onAction(
    {actionId: "showOnMap", input: {}, state: result.state},
    ctx,
  );
  assert.equal(back.view.title, target.name.slice(0, 64));
  assert.equal(
    JSON.stringify(ctx.opened),
    JSON.stringify([{id: "home", state: {focus: target.id}}]),
  );
}

// Unknown targets and views fail loudly instead of corrupting state.
{
  const {context: ctx} = context("list");
  await assert.rejects(
    plugin.onAction({actionId: "openMerchant", input: {}, state: null, target: "nope"}, ctx),
    /INVALID_INPUT/,
  );
  await assert.rejects(plugin.render({state: null}, context("unknown").context));
}

// The v2 map view can receive a focus state when opened from a detail page.
{
  const target = dataset.pois[0];
  const {context: ctx} = context("home");
  const focused = await plugin.render({state: {focus: target.id}}, ctx);
  assert.equal(node(focused.view, "campus-map").focus, target.id);
  assert.equal(node(focused.view, "campus-map").callout.markerId, target.id);
}

// Dataset sanity: unique ids, coordinates near campus, real metadata coverage.
{
  const ids = new Set();
  let rated = 0;
  let priced = 0;
  for (const poi of dataset.pois) {
    assert.ok(poi.id && !ids.has(poi.id), "merchant ids must be unique");
    ids.add(poi.id);
    assert.ok(Math.abs(poi.lat - 30.542) < 0.05, "latitude outside campus area");
    assert.ok(Math.abs(poi.lon - 114.357) < 0.05, "longitude outside campus area");
    assert.ok(poi.name.length <= 64);
    assert.ok(poi.area && poi.kind);
    assert.ok(poi.rating === null || (poi.rating >= 0 && poi.rating <= 5));
    assert.ok(poi.price === null || poi.price > 0);
    if (poi.image) {
      assert.ok(poi.image.startsWith("https://map.baidu.com/"));
      assert.ok(poi.image.length <= 2048);
    }
    rated += poi.rating !== null;
    priced += poi.price !== null;
  }
  assert.ok(rated >= 100, "the dataset should include real ratings");
  assert.ok(priced >= 100, "the dataset should include real prices");
}

console.log(
  `Meal picker v2 passed: ${expectedCount} real merchants, ` +
    "map/location gating, draw, catalog, detail, navigation and budget checks.",
);
