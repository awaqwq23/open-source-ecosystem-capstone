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
assert.equal(plugin.apiVersion, 4);
assert.equal(manifest.apiVersion, 4);
assert.equal(manifest.version, "3.2.0");
assert.deepEqual(manifest.permissions, ["location.read", "network.https"]);
assert.deepEqual(manifest.networkHosts, ["map.baidu.com"]);
assert.deepEqual(manifest.views, ["home", "list", "map", "detail"]);
assert.ok(expectedCount >= 400, "the real dataset should be broad");

function allNodes(view) {
  const out = [];
  const walk = (nodes) => {
    for (const node of nodes) {
      out.push(node);
      if (node.type === "card") walk(node.children);
    }
  };
  walk(view.nodes);
  return out;
}
const node = (view, id) => allNodes(view).find((item) => item.id === id);
const merchantById = (id) => dataset.pois.find((poi) => poi.id === id);

// Home: a drawn hero first, nearby photo rows second, no map on the first screen.
{
  const {context: ctx} = context("home");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.title, "今天吃什么");
  assert.equal(result.view.appearance, "ember");
  assert.equal(result.view.entrance, "fade");
  assert.equal(result.view.layout, undefined);
  assert.equal(node(result.view, "campus-map"), undefined);

  const hero = node(result.view, "result");
  assert.equal(hero.type, "hero");
  assert.equal(hero.style, "paper");
  assert.equal(hero.title, "让命运替你决定");
  assert.equal(hero.actions[0].actionId, "draw");
  assert.equal(hero.actions[0].label, "抽一签");

  const nearby = node(result.view, "nearby-catalog");
  assert.equal(nearby.type, "catalog");
  assert.equal(nearby.search, false);
  assert.equal(nearby.variant, "photo");
  assert.equal(nearby.imageSize, 64);
  assert.equal(nearby.items.length, 5);
  assert.ok(nearby.items.every((item) => item.actionId === "openMerchant"));

  assert.equal(
    result.view.tabs.map((tab) => tab.label).join(","),
    "抽签,商家,地图",
  );
  const nearbyMap = node(result.view, "nearby-map");
  assert.equal(nearbyMap.type, "map");
  assert.equal(nearbyMap.height, 180);
  assert.equal(nearbyMap.markers.length, expectedCount + 1);
  assert.equal(nearbyMap.markers.filter((marker) => marker.image).length, 0);
  assert.ok(nearbyMap.markers.some((marker) => marker.kind === "user"));

  // Drawing never repeats the previous winner; the hero shows the winner.
  let state = result.state;
  let previousId = null;
  for (let i = 0; i < 20; i++) {
    const drawn = await plugin.onAction({actionId: "draw", input: {}, state}, ctx);
    const drawnHero = node(drawn.view, "result");
    const chosen = merchantById(drawn.state.lastId);
    assert.equal(drawnHero.type, "hero");
    assert.equal(drawnHero.style, "overlay");
    assert.equal(drawnHero.animate, true);
    assert.equal(drawnHero.bleed, true);
    assert.equal(drawnHero.title, chosen.name.slice(0, 80));
    assert.ok(drawnHero.subtitle.includes(chosen.kind));
    assert.equal(
      drawnHero.actions.map((button) => button.actionId).join(","),
      "openChosen,draw",
    );
    const stats = node(drawn.view, "result-stats");
    assert.ok(stats, "the drawn result should show scannable stats");
    assert.ok(stats.items.some((item) => item.label === "距离"));
    const drawnMap = node(drawn.view, "nearby-map");
    assert.equal(drawnMap.focus, drawn.state.lastId);
    assert.equal(drawnMap.callout.markerId, drawn.state.lastId);
    if (previousId) assert.notEqual(drawn.state.lastId, previousId);
    previousId = drawn.state.lastId;
    state = drawn.state;
  }

  const accept = await plugin.onAction({actionId: "openChosen", input: {}, state}, ctx);
  assert.equal(ctx.opened.at(-1).id, "detail");
  assert.equal(ctx.opened.at(-1).state.id, state.lastId);
  assert.equal(node(accept.view, "result").type, "hero");

  const acceptedNearby = node(accept.view, "nearby-catalog");
  const first = acceptedNearby.items[0];
  await plugin.onAction(
    {actionId: "openMerchant", input: {}, state, target: first.id},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).state.id, first.id);

  // 标签切到地图时仍记得上次抽中的店，地图会重新聚焦飞行。
  const mapAgain = await plugin.render(
    {state: null},
    context("map").context,
  );
  const rememberedMap = node(mapAgain.view, "campus-map");
  assert.equal(rememberedMap.focus, state.lastId);
  assert.equal(rememberedMap.callout.markerId, state.lastId);
}

// Home can open focused on a recommendation from a detail page.
{
  const target = dataset.pois[0];
  const {context: ctx} = context("home");
  const focused = await plugin.render({state: {focus: target.id}}, ctx);
  assert.equal(node(focused.view, "result").title, target.name.slice(0, 80));
}

// Map: full marker set, location gating, focused callout.
{
  const mapPlugin = boot();
  const {context: ctx} = context("map");
  const result = await mapPlugin.render({state: null}, ctx);
  assert.equal(result.view.title, "今天吃什么");
  assert.equal(result.view.layout, "fill");
  assert.equal(result.view.appearance, "ember");
  assert.equal(
    result.view.tabs.map((tab) => tab.viewId).join(","),
    "home,list,map",
  );
  const map = node(result.view, "campus-map");
  assert.equal(map.type, "map");
  assert.equal(map.markers.length, expectedCount + 1);
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 1);
  assert.ok(map.markers.some((marker) => marker.id === "current-position"));
  assert.equal(map.markers.filter((marker) => marker.image).length, 0);
  assert.ok(
    map.markers.every(
      (marker) => marker.kind === "user" || marker.color,
    ),
  );
  assert.equal(map.callout, undefined);

  const target = dataset.pois[0];
  const focused = await mapPlugin.render({state: {focus: target.id}}, ctx);
  const focusedMap = node(focused.view, "campus-map");
  assert.equal(focusedMap.focus, target.id);
  assert.equal(focusedMap.callout.markerId, target.id);
  assert.equal(focusedMap.callout.style, "plain");

  const actions = node(result.view, "map-actions");
  assert.equal(
    actions.buttons.map((button) => button.actionId).join(","),
    "drawHere",
  );

  const drawn = await mapPlugin.onAction(
    {actionId: "drawHere", input: {}, state: result.state},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).id, "home");
  assert.ok(ctx.opened.at(-1).state.focus);
  assert.equal(node(drawn.view, "campus-map").focus, ctx.opened.at(-1).state.focus);
}

// Far from WHU or location denied: no user marker, the map still renders.
{
  const far = await plugin.render(
    {state: null},
    context("map", {location: {latitude: 39.9042, longitude: 116.4074}}).context,
  );
  assert.equal(
    node(far.view, "campus-map").markers.filter(
      (marker) => marker.kind === "user",
    ).length,
    0,
  );
  const denied = await plugin.render(
    {state: null},
    context("map", {location: null}).context,
  );
  assert.equal(
    node(denied.view, "campus-map").markers.filter(
      (marker) => marker.kind === "user",
    ).length,
    0,
  );
}

// List: photo catalog with search, facets and tappable rows.
{
  const {context: ctx} = context("list");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.layout, "fill");
  assert.equal(result.view.appearance, "ember");
  assert.equal(
    result.view.tabs.map((tab) => tab.viewId).join(","),
    "home,list,map",
  );
  const catalog = node(result.view, "merchant-catalog");
  assert.equal(catalog.type, "catalog");
  assert.equal(catalog.variant, "photo");
  assert.equal(catalog.imageSize, 64);
  assert.equal(catalog.items.length, expectedCount);
  assert.ok(catalog.caption.includes(String(expectedCount)));
  assert.ok(catalog.items.every((item) => item.actionId === "openMerchant"));
  assert.ok(catalog.items.every((item) => item.facets.area && item.facets.kind));
  assert.equal(catalog.filters.map((facet) => facet.id).join(","), "area,kind");
  assert.ok(
    catalog.items.every(
      (item) => item.meta === "" || item.meta.includes("★") || item.meta.includes("¥"),
    ),
  );
  assert.ok(
    catalog.items.every(
      (item) =>
        !item.subtitle.includes("地址未收录") &&
        !item.meta.includes("暂无评分") &&
        !item.meta.includes("价格未收录"),
    ),
  );
  assert.equal(catalog.items.filter((item) => item.image).length, imageCount);
  const listSize = JSON.stringify(result.view).length;
  assert.ok(listSize < 1024 * 1024, "list view must fit the host budget");

  const open = await plugin.onAction(
    {actionId: "openMerchant", input: {}, state: null, target: catalog.items[0].id},
    ctx,
  );
  assert.equal(open.view.title, "今天吃什么");
  assert.equal(ctx.opened.at(-1).id, "detail");
  assert.equal(ctx.opened.at(-1).state.id, catalog.items[0].id);
}

// Detail: hero, stats, chips, info card, compact map and redraw actions.
{
  const target =
    dataset.pois.find((poi) => poi.image && poi.address) ?? dataset.pois[0];
  const {context: ctx} = context("detail");
  const result = await plugin.render({state: {id: target.id}}, ctx);
  assert.equal(result.view.title, target.name.slice(0, 64));
  assert.equal(result.view.appearance, "ember");

  const hero = node(result.view, "detail-hero");
  assert.equal(hero.type, "hero");
  assert.equal(hero.title, target.name.slice(0, 80));
  assert.ok(node(result.view, "detail-stats"));
  assert.ok(result.view.nodes.some((item) => item.id === "source"));

  const map = node(result.view, "detail-map");
  assert.equal(map.type, "map");
  assert.equal(map.height, 160);
  assert.equal(map.focus, target.id);
  assert.equal(map.callout.markerId, target.id);
  assert.equal(map.callout.style, "plain");
  assert.equal(map.markers[0].image, target.image || undefined);

  const address = node(result.view, "address");
  if (target.address) assert.equal(address.text, target.address);
  assert.ok(
    !allNodes(result.view).some((item) => item.text?.includes("未收录")),
  );
  const action = node(result.view, "detail-actions");
  assert.equal(
    action.buttons.map((button) => button.actionId).join(","),
    "openMap,redraw",
  );

  await plugin.onAction(
    {actionId: "openMap", input: {}, state: result.state},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).id, "map");
  assert.equal(ctx.opened.at(-1).state.focus, target.id);

  await plugin.onAction(
    {actionId: "redraw", input: {}, state: result.state},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).id, "home");
  assert.ok(ctx.opened.at(-1).state.focus);
  assert.notEqual(ctx.opened.at(-1).state.focus, target.id);
}

// Unknown targets and views fail loudly instead of corrupting state.
{
  const {context: ctx} = context("list");
  await assert.rejects(
    plugin.onAction(
      {actionId: "openMerchant", input: {}, state: null, target: "nope"},
      ctx,
    ),
    /INVALID_INPUT/,
  );
  await assert.rejects(plugin.render({state: null}, context("unknown").context));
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
  `Meal picker v3 passed: ${expectedCount} real merchants, ` +
    "styled hero, stats, photo rows, map, detail, navigation and budget checks.",
);
