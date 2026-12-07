import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";

const code = readFileSync(new URL("./main.js", import.meta.url), "utf8");
const manifest = JSON.parse(
  readFileSync(new URL("./manifest.json", import.meta.url), "utf8"),
);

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
assert.deepEqual(manifest.permissions, ["location.read"]);
assert.deepEqual(manifest.views, ["home", "list", "detail"]);

const node = (view, id) => view.nodes.find((item) => item.id === id);

// Home: real map node with every merchant and the current position.
{
  const {context: ctx} = context("home");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.title, "今天吃什么");
  assert.equal(result.view.layout, "fill");
  const map = node(result.view, "campus-map");
  assert.equal(map.type, "map");
  assert.ok(map.markers.length >= 24);
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 1);
  assert.ok(map.markers.some((marker) => marker.id === "current-position"));
  const actions = node(result.view, "home-actions");
  assert.equal(
    actions.buttons.map((button) => button.actionId).join(","),
    "draw,openList",
  );

  // Drawing never repeats the previous winner, and the callout matches it.
  let state = result.state;
  let previous = null;
  for (let i = 0; i < 30; i++) {
    const drawn = await plugin.onAction({actionId: "draw", input: {}, state}, ctx);
    const drawnMap = node(drawn.view, "campus-map");
    assert.equal(drawnMap.spotlight.candidates.length, 24);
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
  const catalog = node(result.view, "merchant-catalog");
  assert.equal(catalog.type, "catalog");
  assert.equal(catalog.items.length, 24);
  assert.ok(catalog.items.every((item) => item.actionId === "openMerchant"));
  assert.ok(catalog.items.every((item) => item.facets.area && item.facets.kind));
  assert.equal(catalog.filters.map((facet) => facet.id).join(","), "area,kind");
  assert.ok(catalog.items.every((item) => item.meta.includes("距你") || item.meta.includes("分")));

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
  const {context: ctx} = context("detail");
  const result = await plugin.render({state: {id: "luojia-beef-noodles"}}, ctx);
  assert.equal(result.view.title, "珞珈山牛肉面");
  const map = node(result.view, "detail-map");
  assert.equal(map.type, "map");
  assert.equal(map.focus, "luojia-beef-noodles");
  assert.equal(map.callout.markerId, "luojia-beef-noodles");
  assert.ok(result.view.nodes.some((item) => item.text?.includes("地址：")));
  const action = node(result.view, "detail-actions");
  assert.equal(action.buttons[0].actionId, "showOnMap");

  const back = await plugin.onAction(
    {actionId: "showOnMap", input: {}, state: result.state},
    ctx,
  );
  assert.equal(back.view.title, "珞珈山牛肉面");
  assert.equal(
    JSON.stringify(ctx.opened),
    JSON.stringify([{id: "home", state: {focus: "luojia-beef-noodles"}}]),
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
  const {context: ctx} = context("home");
  const result = await plugin.render({state: {focus: "ruojia"}}, ctx);
  const map = node(result.view, "campus-map");
  assert.equal(map.focus, undefined);
  const focused = await plugin.render({state: {focus: "luojia-beef-noodles"}}, ctx);
  assert.equal(node(focused.view, "campus-map").focus, "luojia-beef-noodles");
  assert.equal(
    node(focused.view, "campus-map").callout.markerId,
    "luojia-beef-noodles",
  );
}

// Mock data stays inside the declared facets and near the real campus.
{
  const {context: ctx} = context("list");
  const catalog = node((await plugin.render({state: null}, ctx)).view, "merchant-catalog");
  const areas = new Set(catalog.filters[0].options.map((option) => option.value));
  const kinds = new Set(catalog.filters[1].options.map((option) => option.value));
  const ids = new Set();
  for (const item of catalog.items) {
    assert.ok(item.id && !ids.has(item.id), "merchant ids must be unique");
    ids.add(item.id);
    assert.ok(areas.has(item.facets.area), "unknown area " + item.facets.area);
    assert.ok(kinds.has(item.facets.kind), "unknown kind " + item.facets.kind);
    assert.ok(item.title.length <= 64);
    assert.ok(item.subtitle.length <= 160);
  }
}

console.log("Meal picker v2 passed: map, location gating, draw, catalog, detail and navigation.");
