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
assert.deepEqual(manifest.views, ["home", "list", "map", "detail"]);
assert.ok(expectedCount >= 400, "the real dataset should be broad");

const node = (view, id) => view.nodes.find((item) => item.id === id);
const merchantById = (id) => dataset.pois.find((poi) => poi.id === id);

// Home: decision card first, nearby list second, no map on the first screen.
{
  const {context: ctx} = context("home");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.title, "今天吃什么");
  assert.equal(result.view.layout, undefined);
  assert.equal(node(result.view, "campus-map"), undefined);

  const card = node(result.view, "result");
  assert.equal(card.type, "card");
  assert.ok(card.children.some((item) => item.id === "result-title"));
  const drawButton = card.children.find((item) => item.id === "draw");
  assert.equal(drawButton.actionId, "draw");
  assert.equal(drawButton.label, "帮我选");

  const nearby = node(result.view, "nearby-catalog");
  assert.equal(nearby.type, "catalog");
  assert.equal(nearby.search, false);
  assert.equal(nearby.items.length, 6);
  assert.ok(nearby.items.every((item) => item.actionId === "openMerchant"));

  const actions = node(result.view, "home-actions");
  assert.equal(
    actions.buttons.map((button) => button.actionId).join(","),
    "openList,openMap",
  );

  // Drawing never repeats the previous winner; the card shows the winner.
  let state = result.state;
  let previousId = null;
  for (let i = 0; i < 20; i++) {
    const drawn = await plugin.onAction({actionId: "draw", input: {}, state}, ctx);
    const drawnCard = node(drawn.view, "result");
    const media = drawnCard.children.find((item) => item.type === "media");
    const chosen = merchantById(drawn.state.lastId);
    assert.ok(media, "the drawn result should render a media card");
    assert.equal(media.title, chosen.name.slice(0, 80));
    assert.ok(media.subtitle.includes(chosen.kind));
    if (previousId) assert.notEqual(drawn.state.lastId, previousId);
    previousId = drawn.state.lastId;
    const buttons = drawnCard.children.find((item) => item.id === "result-actions");
    assert.equal(
      buttons.buttons.map((button) => button.actionId).join(","),
      "openChosen,draw",
    );
    state = drawn.state;
  }

  const accept = await plugin.onAction({actionId: "openChosen", input: {}, state}, ctx);
  assert.equal(ctx.opened.at(-1).id, "detail");
  assert.equal(ctx.opened.at(-1).state.id, state.lastId);
  assert.equal(node(accept.view, "result").type, "card");

  const listOpen = await plugin.onAction(
    {actionId: "openList", input: {}, state},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).id, "list");
  assert.equal(node(listOpen.view, "nearby-catalog").items.length, 6);

  const mapOpen = await plugin.onAction(
    {actionId: "openMap", input: {}, state},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).id, "map");
  assert.equal(ctx.opened.at(-1).state.focus, state.lastId);
  assert.equal(node(mapOpen.view, "result").type, "card");

  const acceptedNearby = node(accept.view, "nearby-catalog");
  const first = acceptedNearby.items[0];
  await plugin.onAction(
    {actionId: "openMerchant", input: {}, state, target: first.id},
    ctx,
  );
  assert.equal(ctx.opened.at(-1).state.id, first.id);
}

// Home can open focused on a recommendation from a detail page.
{
  const target = dataset.pois[0];
  const {context: ctx} = context("home");
  const focused = await plugin.render({state: {focus: target.id}}, ctx);
  const media = node(focused.view, "result").children.find(
    (item) => item.type === "media",
  );
  assert.equal(media.title, target.name.slice(0, 80));
}

// Map: full marker set, location gating, focused callout.
{
  const {context: ctx} = context("map");
  const result = await plugin.render({state: null}, ctx);
  assert.equal(result.view.title, "地图");
  assert.equal(result.view.layout, "fill");
  const map = node(result.view, "campus-map");
  assert.equal(map.type, "map");
  assert.equal(map.markers.length, expectedCount + 1);
  assert.equal(map.markers.filter((marker) => marker.kind === "user").length, 1);
  assert.ok(map.markers.some((marker) => marker.id === "current-position"));
  assert.equal(
    map.markers.filter((marker) => marker.image).length,
    imageCount,
  );
  assert.ok(
    map.markers.every(
      (marker) => !marker.image || marker.image.startsWith("https://map.baidu.com/"),
    ),
  );
  assert.equal(map.callout, undefined);

  const target = dataset.pois[0];
  const focused = await plugin.render({state: {focus: target.id}}, ctx);
  const focusedMap = node(focused.view, "campus-map");
  assert.equal(focusedMap.focus, target.id);
  assert.equal(focusedMap.callout.markerId, target.id);
  assert.equal(focusedMap.callout.style, "plain");

  const actions = node(result.view, "map-actions");
  assert.equal(
    actions.buttons.map((button) => button.actionId).join(","),
    "drawHere,openList",
  );

  const drawn = await plugin.onAction(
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
  assert.equal(open.view.title, "商家列表");
  assert.equal(ctx.opened.at(-1).id, "detail");
  assert.equal(ctx.opened.at(-1).state.id, catalog.items[0].id);
}

// Detail: compact map, only available metadata, map and redraw actions.
{
  const target =
    dataset.pois.find((poi) => poi.image && poi.address) ?? dataset.pois[0];
  const {context: ctx} = context("detail");
  const result = await plugin.render({state: {id: target.id}}, ctx);
  assert.equal(result.view.title, target.name.slice(0, 64));
  const map = node(result.view, "detail-map");
  assert.equal(map.type, "map");
  assert.equal(map.height, 160);
  assert.equal(map.focus, target.id);
  assert.equal(map.callout.markerId, target.id);
  assert.equal(map.callout.style, "plain");
  assert.equal(map.markers[0].image, target.image || undefined);
  assert.ok(result.view.nodes.some((item) => item.id === "stat"));
  assert.ok(result.view.nodes.some((item) => item.text === target.address));
  assert.ok(result.view.nodes.some((item) => item.text?.startsWith("数据来源：")));
  assert.ok(
    !result.view.nodes.some((item) => item.text?.includes("未收录")),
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
  `Meal picker v2 passed: ${expectedCount} real merchants, ` +
    "decision card, catalog, map, detail, navigation and budget checks.",
);
