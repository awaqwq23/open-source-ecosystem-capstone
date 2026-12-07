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
function ratingText(merchant) {
  return merchant.rating === null
    ? "暂无评分"
    : merchant.rating.toFixed(1) + " 分";
}

/** @param {Merchant} merchant */
function priceText(merchant) {
  return merchant.price === null
    ? "价格未收录"
    : "人均 ¥" + Math.round(merchant.price);
}

/** @param {Merchant} merchant */
function sourceText(merchant) {
  if (merchant.source === "baidu+osm") return "百度地图 + OpenStreetMap";
  if (merchant.source === "baidu") return "百度地图";
  return "OpenStreetMap";
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function calloutFor(merchant, user) {
  const lines = [
    ratingText(merchant) + " · " + priceText(merchant),
    merchant.area +
      " · " +
      merchant.kind +
      (user ? " · 距你 " + formatDistance(distanceMeters(user, merchant)) : ""),
  ];
  const info = merchant.address
    ? merchant.address
    : merchant.hours
      ? "营业：" + merchant.hours
      : merchant.tags.length
        ? merchant.tags.slice(0, 3).join(" / ")
        : "";
  if (info) lines.push(truncate(info, 120));
  return {
    markerId: merchant.id,
    title: truncate(merchant.name, 64),
    lines,
    style: "comic",
    accent: AREA_COLORS[merchant.area] || "amber",
  };
}

/**
 * @param {MealState} state
 * @param {{spotlight?:unknown,focus?:string,callout?:unknown}|null} options
 * @returns {Result}
 */
function homeResult(state, options) {
  /** @type {any[]} */
  const markers = MERCHANTS.map((merchant) => {
    const marker = {
      id: merchant.id,
      position: {lat: merchant.lat, lng: merchant.lng},
      title: truncate(merchant.name, 64),
      color: AREA_COLORS[merchant.area] || "amber",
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
  if (options && options.spotlight) map.spotlight = options.spotlight;
  if (options && options.focus) map.focus = options.focus;
  if (options && options.callout) map.callout = options.callout;
  return {
    state,
    view: {
      title: "今天吃什么",
      layout: "fill",
      nodes: [
        map,
        {
          type: "text",
          id: "home-note",
          text: "共 " + MERCHANTS.length + " 家 · " + DATA_NOTE,
          tone: "muted",
        },
        {
          type: "actions",
          id: "home-actions",
          buttons: [
            {id: "draw", label: "今天吃什么", actionId: "draw", style: "primary"},
            {id: "open-list", label: "商家列表", actionId: "openList", style: "secondary"},
          ],
        },
      ],
    },
  };
}

/** @param {Ctx} context @returns {Promise<Result>} */
async function renderList(context) {
  const user = await readUser(context);
  const items = MERCHANTS.map((merchant) => {
    const distance = user ? distanceMeters(user, merchant) : null;
    const meta =
      ratingText(merchant) +
      " · " +
      priceText(merchant) +
      (distance === null ? "" : " · 距你 " + formatDistance(distance));
    const item = {
      id: merchant.id,
      title: truncate(merchant.name, 80),
      subtitle: merchant.kind + " · " + (merchant.address || "地址未收录"),
      meta,
      tag: merchant.area,
      keywords: truncate(
        [merchant.area, merchant.kind, merchant.address]
          .concat(merchant.tags)
          .join(" "),
        512,
      ),
      facets: {area: merchant.area, kind: merchant.kind},
      actionId: "openMerchant",
    };
    if (merchant.image) item.image = merchant.image;
    return item;
  });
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
          items,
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
  const distance = user ? distanceMeters(user, merchant) : null;
  /** @type {any} */
  const map = {
    type: "map",
    id: "detail-map",
    center: {lat: merchant.lat, lng: merchant.lng},
    zoom: 16.2,
    height: 220,
    focus: merchant.id,
    markers: [
      merchant.image
        ? {
            id: merchant.id,
            position: {lat: merchant.lat, lng: merchant.lng},
            title: truncate(merchant.name, 64),
            color: AREA_COLORS[merchant.area] || "amber",
            image: merchant.image,
          }
        : {
            id: merchant.id,
            position: {lat: merchant.lat, lng: merchant.lng},
            title: truncate(merchant.name, 64),
            color: AREA_COLORS[merchant.area] || "amber",
          },
    ],
    callout: calloutFor(merchant, user),
  };
  /** @type {any[]} */
  const nodes = [map];
  const lines = [
    ratingText(merchant) +
      " · " +
      priceText(merchant) +
      " · " +
      merchant.area +
      " · " +
      merchant.kind +
      (distance === null ? "" : " · 距你 " + formatDistance(distance)),
    "地址：" + (merchant.address || "未收录"),
    "营业时间：" + (merchant.hours || "未收录"),
    "电话：" + (merchant.phone || "未收录"),
  ];
  if (merchant.tags.length) {
    lines.push("标签：" + merchant.tags.slice(0, 6).join("、"));
  }
  lines.push("数据来源：" + sourceText(merchant));
  lines.forEach((text, index) => {
    nodes.push({type: "text", id: "detail-info-" + index, text});
  });
  nodes.push({
    type: "actions",
    id: "detail-actions",
    buttons: [
      {id: "show-on-map", label: "在地图上查看", actionId: "showOnMap", style: "primary"},
    ],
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
            {id: "open-list", label: "返回商家列表", actionId: "openList", style: "primary"},
          ],
        },
      ],
    },
  };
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
        typeof raw.focus === "string" && merchantById(raw.focus) ? raw.focus : null;
      const user = await readUser(context);
      const target = focus ? merchantById(focus) : null;
      const options = target
        ? {focus: target.id, callout: calloutFor(target, user)}
        : null;
      return homeResult({user, lastId: state.lastId}, options);
    }
    if (context.viewId === "list") return renderList(context);
    if (context.viewId === "detail") return renderDetail(request, context);
    throw new Error("INVALID_INPUT");
  },
  /** @param {ActionRequest} request @param {Ctx} context */
  async onAction(request, context) {
    const action = request.actionId;
    if (context.viewId === "home") {
      if (action === "draw") {
        const state = readState(request.state);
        const pool =
          MERCHANTS.length > 1 && state.lastId
            ? MERCHANTS.filter((merchant) => merchant.id !== state.lastId)
            : MERCHANTS;
        const chosen = pool[Math.floor(Math.random() * pool.length)] || MERCHANTS[0];
        return homeResult(
          {user: state.user, lastId: chosen.id},
          {
            spotlight: {
              candidates: MERCHANTS.map((merchant) => merchant.id),
              selected: chosen.id,
              durationMs: 1800,
            },
            callout: calloutFor(chosen, state.user),
          },
        );
      }
      if (action === "openList") {
        const state = readState(request.state);
        await context.host.openView("list");
        return homeResult(state, null);
      }
      if (action === "openMerchant") {
        const target =
          typeof request.target === "string" ? merchantById(request.target) : null;
        if (!target) throw new Error("INVALID_INPUT");
        const state = readState(request.state);
        await context.host.openView("detail", {id: target.id});
        return homeResult(state, null);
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
      if (action === "showOnMap") {
        await context.host.openView("home", {focus: merchant.id});
        return detailResult(merchant, await readUser(context));
      }
      throw new Error("INVALID_INPUT");
    }
    throw new Error("INVALID_INPUT");
  },
};
