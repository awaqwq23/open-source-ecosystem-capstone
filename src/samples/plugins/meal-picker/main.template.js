// @ts-check
/**
 * @typedef {import("../../../plugin/luotopia-plugin-sdk/index").PluginContext} Ctx
 * @typedef {import("../../../plugin/luotopia-plugin-sdk/index").PluginResult} Result
 * @typedef {import("../../../plugin/luotopia-plugin-sdk/index").ActionRequest} ActionRequest
 * @typedef {{lat:number,lng:number}} Point
 * @typedef {{id:string,name:string,area:string,kind:string,lat:number,lng:number,rating:number|null,price:number|null,address:string,hours:string,phone:string,tags:string[],image:string,source:string}} Merchant
 * @typedef {{user:Point|null,lastId:string|null}} MealState
 */

const MERCHANTS = __MERCHANTS__;
const WHU_CENTER = {lat: 30.542, lng: 114.357};
const MAX_USER_DISTANCE_METERS = 30000;
const DATA_NOTE = "商家数据与图片来自百度地图与 OpenStreetMap（演示用途）";
const AREA_ORDER = ["文理学部", "工学部", "信息学部", "医学部", "周边"];
const KIND_ORDER = ["中餐", "快餐", "面食", "小吃", "饮品", "甜品", "火锅", "烧烤", "酒吧", "其他"];
const AREA_COLORS = {
  文理学部: "amber",
  工学部: "sky",
  信息学部: "green",
  医学部: "pink",
  周边: "slate",
};

const AREA_OPTIONS = [];
const KIND_OPTIONS = [];
for (const merchant of MERCHANTS) {
  if (!AREA_OPTIONS.includes(merchant.area)) AREA_OPTIONS.push(merchant.area);
  if (!KIND_OPTIONS.includes(merchant.kind)) KIND_OPTIONS.push(merchant.kind);
}
AREA_OPTIONS.sort((left, right) => {
  const a = AREA_ORDER.indexOf(left);
  const b = AREA_ORDER.indexOf(right);
  return (a < 0 ? 99 : a) - (b < 0 ? 99 : b);
});
KIND_OPTIONS.sort((left, right) => {
  const a = KIND_ORDER.indexOf(left);
  const b = KIND_ORDER.indexOf(right);
  return (a < 0 ? 99 : a) - (b < 0 ? 99 : b);
});

/** @param {string} id @returns {Merchant|null} */
function merchantById(id) {
  for (const merchant of MERCHANTS) {
    if (merchant.id === id) return merchant;
  }
  return null;
}

/** @param {unknown} value @returns {Point|null} */
function asPoint(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const point = /** @type {{lat?:unknown,lng?:unknown}} */ (value);
  if (
    typeof point.lat !== "number" ||
    typeof point.lng !== "number" ||
    !Number.isFinite(point.lat) ||
    !Number.isFinite(point.lng) ||
    point.lat < -90 ||
    point.lat > 90 ||
    point.lng < -180 ||
    point.lng > 180
  ) {
    return null;
  }
  return {lat: point.lat, lng: point.lng};
}

/** @param {string} text @param {number} max */
function truncate(text, max) {
  return text.length <= max ? text : text.slice(0, max);
}

/** @param {number} meters */
function formatDistance(meters) {
  return meters >= 1000
    ? (meters / 1000).toFixed(1) + " km"
    : Math.round(meters / 10) * 10 + " m";
}

/** @param {Point} a @param {Point} b */
function distanceMeters(a, b) {
  const rad = (degrees) => (degrees * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const lat1 = rad(a.lat);
  const lat2 = rad(b.lat);
  const h =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return 2 * 6371000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** @param {Ctx} context @returns {Promise<Point|null>} */
async function readUser(context) {
  try {
    const fix = await context.host.location.get();
    if (!fix) return null;
    const user = asPoint({lat: fix.latitude, lng: fix.longitude});
    if (!user) return null;
    if (distanceMeters(user, WHU_CENTER) > MAX_USER_DISTANCE_METERS) return null;
    return user;
  } catch (_) {
    return null;
  }
}

/** @param {unknown} value @returns {MealState} */
function readState(value) {
  const raw =
    value && typeof value === "object" && !Array.isArray(value)
      ? /** @type {{user?:unknown,lastId?:unknown}} */ (value)
      : {};
  return {
    user: asPoint(raw.user),
    lastId:
      typeof raw.lastId === "string" && merchantById(raw.lastId)
        ? raw.lastId
        : null,
  };
}

/** @param {Merchant} merchant */
/** @param {Merchant} merchant */
function ratingText(merchant) {
  return merchant.rating === null ? "" : "★ " + merchant.rating.toFixed(1);
}

/** @param {Merchant} merchant */
function priceText(merchant) {
  return merchant.price === null ? "" : "¥" + Math.round(merchant.price);
}

/** @param {Merchant} merchant */
function sourceText(merchant) {
  if (merchant.source === "baidu+osm") return "百度地图 + OpenStreetMap";
  if (merchant.source === "baidu") return "百度地图";
  return "OpenStreetMap";
}

/** @param {string[]} parts */
function joinParts(parts) {
  return parts.filter((part) => part).join(" · ");
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function distanceText(merchant, user) {
  return user ? "距你 " + formatDistance(distanceMeters(user, merchant)) : "";
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function statsText(merchant, user) {
  return joinParts([
    ratingText(merchant),
    priceText(merchant),
    distanceText(merchant, user),
  ]);
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function merchantSubtitle(merchant, user) {
  return joinParts([merchant.kind, distanceText(merchant, user)]);
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function calloutFor(merchant, user) {
  const lines = [
    statsText(merchant, user),
    merchant.area + " · " + merchant.kind,
  ].filter((line) => line);
  return {
    markerId: merchant.id,
    title: truncate(merchant.name, 64),
    lines,
    style: "plain",
  };
}

/** @param {Point|null} user @returns {Merchant[]} */
function nearbyMerchants(user) {
  const list = MERCHANTS.slice();
  if (user) {
    list.sort(
      (left, right) => distanceMeters(user, left) - distanceMeters(user, right),
    );
  }
  return list.slice(0, 6);
}

/**
 * Baidu thumbnails are requested at 120px by default; the result card asks the
 * same service for a larger render so the hero image is not upscaled.
 * @param {Merchant} merchant
 */
function heroImage(merchant) {
  if (!merchant.image) return "";
  return merchant.image.replace(
    /([?&])width=120&height=120/,
    "$1width=640&height=640",
  );
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 * @param {boolean} includeFacets
 */
function merchantItem(merchant, user, includeFacets = true) {
  const item = {
    id: merchant.id,
    title: truncate(merchant.name, 80),
    subtitle: merchantSubtitle(merchant, user),
    meta: joinParts([ratingText(merchant), priceText(merchant)]),
    tag: merchant.area,
    keywords: truncate(
      [merchant.area, merchant.kind, merchant.address]
        .concat(merchant.tags)
        .join(" "),
      512,
    ),
    actionId: "openMerchant",
  };
  if (includeFacets) {
    item.facets = {area: merchant.area, kind: merchant.kind};
  }
  if (merchant.image) item.image = merchant.image;
  return item;
}

/**
 * @param {MealState} state
 * @returns {Result}
 */
function homeResult(state) {
  const chosen = state.lastId ? merchantById(state.lastId) : null;
  const nodes = [];
  if (chosen) {
    const media = {
      type: "media",
      id: "result-media",
      title: truncate(chosen.name, 80),
      subtitle: joinParts([statsText(chosen, state.user), chosen.kind]),
    };
    const hero = heroImage(chosen);
    if (hero) media.image = hero;
    if (chosen.address) media.caption = truncate(chosen.address, 120);
    nodes.push({
      type: "card",
      id: "result",
      children: [
        media,
        {
          type: "actions",
          id: "result-actions",
          buttons: [
            {
              id: "accept",
              label: "就它了",
              actionId: "openChosen",
              style: "primary",
            },
            {
              id: "again",
              label: "再抽一次",
              actionId: "draw",
              style: "secondary",
            },
          ],
        },
      ],
    });
  } else {
    nodes.push({
      type: "card",
      id: "result",
      children: [
        {
          type: "text",
          id: "result-title",
          text: "让命运替你决定",
          style: "title",
        },
        {
          type: "text",
          id: "result-hint",
          text: "从附近 " + MERCHANTS.length + " 家店里随机挑一家。",
          style: "caption",
        },
        {
          type: "button",
          id: "draw",
          label: "帮我选",
          actionId: "draw",
          style: "primary",
        },
      ],
    });
  }
  nodes.push({
    type: "actions",
    id: "home-actions",
    buttons: [
      {
        id: "open-list",
        label: "商家列表",
        actionId: "openList",
        style: "secondary",
      },
      {
        id: "open-map",
        label: "地图",
        actionId: "openMap",
        style: "secondary",
      },
    ],
  });
  nodes.push({
    type: "catalog",
    id: "nearby-catalog",
    caption: "附近商家",
    search: false,
    emptyText: "附近还没有收录商家",
    items: nearbyMerchants(state.user).map((merchant) =>
      merchantItem(merchant, state.user, false),
    ),
  });
  nodes.push({
    type: "text",
    id: "home-note",
    text: DATA_NOTE,
    style: "caption",
    tone: "muted",
  });
  return {state, view: {title: "今天吃什么", nodes}};
}

/** @param {MealState} state @param {string|null} focusId @returns {Result} */
function mapResult(state, focusId) {
  const markers = MERCHANTS.map((merchant) => {
    const marker = {
      id: merchant.id,
      position: {lat: merchant.lat, lng: merchant.lng},
      title: truncate(merchant.name, 64),
      actionId: "openMerchant",
    };
    if (merchant.image) marker.image = merchant.image;
    return marker;
  });
  if (state.user) {
    markers.push({
      id: "current-position",
      position: {lat: state.user.lat, lng: state.user.lng},
      title: "我的位置",
      kind: "user",
    });
  }
  /** @type {any} */
  const map = {
    type: "map",
    id: "campus-map",
    center: {lat: WHU_CENTER.lat, lng: WHU_CENTER.lng},
    zoom: 13.8,
    markers,
  };
  const target = focusId
    ? merchantById(focusId)
    : state.lastId
      ? merchantById(state.lastId)
      : null;
  if (target) {
    map.focus = target.id;
    map.callout = calloutFor(target, state.user);
  }
  return {
    state,
    view: {
      title: "地图",
      layout: "fill",
      nodes: [
        map,
        {
          type: "actions",
          id: "map-actions",
          buttons: [
            {
              id: "draw",
              label: "帮我选",
              actionId: "drawHere",
              style: "primary",
            },
            {
              id: "open-list",
              label: "商家列表",
              actionId: "openList",
              style: "secondary",
            },
          ],
        },
      ],
    },
  };
}

/** @param {Ctx} context @returns {Promise<Result>} */
async function renderList(context) {
  const user = await readUser(context);
  return {
    state: null,
    view: {
      title: "商家列表",
      layout: "fill",
      nodes: [
        {
          type: "catalog",
          id: "merchant-catalog",
          caption: "共 " + MERCHANTS.length + " 家 · " + DATA_NOTE,
          searchPlaceholder: "搜索餐馆、菜系或地点",
          emptyText: "没有找到匹配的商家",
          items: MERCHANTS.map((merchant) => merchantItem(merchant, user)),
          filters: [
            {
              id: "area",
              label: "区域",
              options: AREA_OPTIONS.map((value) => ({value, label: value})),
            },
            {
              id: "kind",
              label: "类型",
              options: KIND_OPTIONS.map((value) => ({value, label: value})),
            },
          ],
        },
      ],
    },
  };
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 * @returns {Result}
 */
function detailResult(merchant, user) {
  /** @type {any} */
  const marker = {
    id: merchant.id,
    position: {lat: merchant.lat, lng: merchant.lng},
    title: truncate(merchant.name, 64),
  };
  if (merchant.image) marker.image = merchant.image;
  /** @type {any} */
  const map = {
    type: "map",
    id: "detail-map",
    center: {lat: merchant.lat, lng: merchant.lng},
    zoom: 16.2,
    height: 160,
    focus: merchant.id,
    markers: [marker],
    callout: calloutFor(merchant, user),
  };
  const nodes = [map];
  nodes.push({
    type: "text",
    id: "stat",
    text: joinParts([
      ratingText(merchant),
      priceText(merchant),
      merchant.area,
      merchant.kind,
      distanceText(merchant, user),
    ]),
    style: "subtitle",
  });
  if (merchant.address) {
    nodes.push({type: "text", id: "address", text: merchant.address});
  }
  if (merchant.hours) {
    nodes.push({
      type: "text",
      id: "hours",
      text: "营业时间：" + merchant.hours,
      style: "caption",
      tone: "muted",
    });
  }
  if (merchant.phone) {
    nodes.push({
      type: "text",
      id: "phone",
      text: "电话：" + merchant.phone,
      style: "caption",
      tone: "muted",
    });
  }
  if (merchant.tags.length) {
    nodes.push({
      type: "text",
      id: "tags",
      text: merchant.tags
        .slice(0, 4)
        .map((tag) => "#" + tag)
        .join("  "),
      style: "caption",
      tone: "muted",
    });
  }
  nodes.push({
    type: "actions",
    id: "detail-actions",
    buttons: [
      {id: "open-map", label: "打开地图", actionId: "openMap", style: "primary"},
      {id: "another", label: "换一家", actionId: "redraw", style: "secondary"},
    ],
  });
  nodes.push({
    type: "text",
    id: "source",
    text: "数据来源：" + sourceText(merchant),
    style: "caption",
    tone: "muted",
  });
  return {state: {id: merchant.id}, view: {title: truncate(merchant.name, 64), nodes}};
}

/** @returns {Result} */
function missingDetail() {
  return {
    state: null,
    view: {
      title: "商家详情",
      nodes: [
        {type: "text", id: "missing", text: "没有找到这家商家。", tone: "error"},
        {
          type: "actions",
          id: "missing-actions",
          buttons: [
            {
              id: "open-list",
              label: "返回商家列表",
              actionId: "openList",
              style: "primary",
            },
          ],
        },
      ],
    },
  };
}

/** @param {string} excludedId @returns {Merchant} */
function drawMerchant(excludedId) {
  const pool =
    MERCHANTS.length > 1 && excludedId
      ? MERCHANTS.filter((merchant) => merchant.id !== excludedId)
      : MERCHANTS;
  return pool[Math.floor(Math.random() * pool.length)] || MERCHANTS[0];
}

/** @param {ActionRequest} request @param {Ctx} context @returns {Promise<Result>} */
async function renderDetail(request, context) {
  const raw =
    request.state && typeof request.state === "object" && !Array.isArray(request.state)
      ? /** @type {{id?:unknown}} */ (request.state)
      : {};
  const merchant = typeof raw.id === "string" ? merchantById(raw.id) : null;
  if (!merchant) return missingDetail();
  return detailResult(merchant, await readUser(context));
}

/** @type {import("../../../plugin/luotopia-plugin-sdk/index").LuotopiaPlugin} */
globalThis.luotopiaPlugin = {
  apiVersion: 2,
  /** @param {{state:unknown}} request @param {Ctx} context */
  async render(request, context) {
    if (context.viewId === "home") {
      const raw =
        request.state && typeof request.state === "object" && !Array.isArray(request.state)
          ? /** @type {{focus?:unknown}} */ (request.state)
          : {};
      const state = readState(raw);
      const focus =
        typeof raw.focus === "string" && merchantById(raw.focus)
          ? raw.focus
          : null;
      const user = await readUser(context);
      return homeResult({
        user,
        lastId: focus || state.lastId,
      });
    }
    if (context.viewId === "map") {
      const raw =
        request.state && typeof request.state === "object" && !Array.isArray(request.state)
          ? /** @type {{focus?:unknown}} */ (request.state)
          : {};
      const state = readState(raw);
      const user = await readUser(context);
      const focus =
        typeof raw.focus === "string" && merchantById(raw.focus)
          ? raw.focus
          : null;
      return mapResult({user, lastId: focus || state.lastId}, focus);
    }
    if (context.viewId === "list") return renderList(context);
    if (context.viewId === "detail") return renderDetail(request, context);
    throw new Error("INVALID_INPUT");
  },
  /** @param {ActionRequest} request @param {Ctx} context */
  async onAction(request, context) {
    const action = request.actionId;
    const state = readState(request.state);
    if (context.viewId === "home") {
      if (action === "draw") {
        const chosen = drawMerchant(state.lastId);
        return homeResult({user: state.user, lastId: chosen.id});
      }
      if (action === "openChosen") {
        const target = state.lastId ? merchantById(state.lastId) : null;
        if (!target) throw new Error("INVALID_INPUT");
        await context.host.openView("detail", {id: target.id});
        return homeResult(state);
      }
      if (action === "openList") {
        await context.host.openView("list");
        return homeResult(state);
      }
      if (action === "openMap") {
        await context.host.openView(
          "map",
          state.lastId ? {focus: state.lastId} : undefined,
        );
        return homeResult(state);
      }
      if (action === "openMerchant") {
        const target =
          typeof request.target === "string" ? merchantById(request.target) : null;
        if (!target) throw new Error("INVALID_INPUT");
        await context.host.openView("detail", {id: target.id});
        return homeResult(state);
      }
      throw new Error("INVALID_INPUT");
    }
    if (context.viewId === "map") {
      if (action === "drawHere") {
        const chosen = drawMerchant(state.lastId);
        await context.host.openView("home", {focus: chosen.id});
        return mapResult({user: state.user, lastId: chosen.id}, chosen.id);
      }
      if (action === "openList") {
        await context.host.openView("list");
        return mapResult(state, null);
      }
      if (action === "openMerchant") {
        const target =
          typeof request.target === "string" ? merchantById(request.target) : null;
        if (!target) throw new Error("INVALID_INPUT");
        await context.host.openView("detail", {id: target.id});
        return mapResult(state, null);
      }
      throw new Error("INVALID_INPUT");
    }
    if (context.viewId === "list") {
      if (action === "openMerchant") {
        const target =
          typeof request.target === "string" ? merchantById(request.target) : null;
        if (!target) throw new Error("INVALID_INPUT");
        await context.host.openView("detail", {id: target.id});
        return renderList(context);
      }
      throw new Error("INVALID_INPUT");
    }
    if (context.viewId === "detail") {
      const raw =
        request.state && typeof request.state === "object" && !Array.isArray(request.state)
          ? /** @type {{id?:unknown}} */ (request.state)
          : {};
      const merchant = typeof raw.id === "string" ? merchantById(raw.id) : null;
      if (action === "openList") {
        await context.host.openView("list");
        return missingDetail();
      }
      if (!merchant) throw new Error("INVALID_INPUT");
      if (action === "openMap") {
        await context.host.openView("map", {focus: merchant.id});
        return detailResult(merchant, await readUser(context));
      }
      if (action === "redraw") {
        const chosen = drawMerchant(merchant.id);
        await context.host.openView("home", {focus: chosen.id});
        return detailResult(merchant, await readUser(context));
      }
      throw new Error("INVALID_INPUT");
    }
    throw new Error("INVALID_INPUT");
  },
};
