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
const NEARBY_LIMIT = 5;
const PICK_RADIUS_METERS = 800;
const DATA_NOTE = "商家数据与图片来自百度地图与 OpenStreetMap（演示用途）";
const VIEW_TABS = [
  {label: "抽签", viewId: "home"},
  {label: "商家", viewId: "list"},
  {label: "地图", viewId: "map"},
];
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
  if (!user) return "";
  const meters = distanceMeters(user, merchant);
  return meters >= 1000
    ? (meters / 1000).toFixed(1) + " km"
    : Math.round(meters / 10) * 10 + " m";
}

/**
 * @param {Merchant} merchant
 * @param {Point|null} user
 */
function walkText(merchant, user) {
  if (!user) return "";
  const meters = distanceMeters(user, merchant);
  if (meters > 2000) return "";
  return "步行约 " + Math.max(1, Math.round(meters / 80)) + " 分钟";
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
  return list.slice(0, NEARBY_LIMIT);
}

/**
 * 抽签池按距离收拢：附近 800m 内足够多时只从近处抽，避免抽到几公里外。
 * @param {Point|null} user @returns {Merchant[]}
 */
function drawPool(user) {
  if (!user) return MERCHANTS;
  const sorted = MERCHANTS.slice().sort(
    (left, right) => distanceMeters(user, left) - distanceMeters(user, right),
  );
  const near = sorted.filter(
    (merchant) => distanceMeters(user, merchant) <= PICK_RADIUS_METERS,
  );
  if (near.length >= NEARBY_LIMIT) return near;
  return sorted.slice(0, Math.min(60, sorted.length));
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
 * 首页附近地图：只放附近几家与当前位置，避免 505 个标记压垮首屏。
 * @param {MealState} state
 * @param {Merchant|null} chosen
 * @param {Merchant[]} nearby
 */
function nearbyMap(state, chosen, nearby) {
  const markers = nearby.map((merchant) => {
    const marker = {
      id: merchant.id,
      position: {lat: merchant.lat, lng: merchant.lng},
      title: truncate(merchant.name, 64),
      actionId: "openMerchant",
    };
    if (merchant.image) marker.image = merchant.image;
    return marker;
  });
  if (chosen && !nearby.some((merchant) => merchant.id === chosen.id)) {
    const marker = {
      id: chosen.id,
      position: {lat: chosen.lat, lng: chosen.lng},
      title: truncate(chosen.name, 64),
      actionId: "openMerchant",
    };
    if (chosen.image) marker.image = chosen.image;
    markers.push(marker);
  }
  if (state.user) {
    markers.push({
      id: "current-position",
      position: {lat: state.user.lat, lng: state.user.lng},
      title: "我的位置",
      kind: "user",
    });
  }
  const center = state.user || WHU_CENTER;
  /** @type {any} */
  const map = {
    type: "map",
    id: "nearby-map",
    center: {lat: center.lat, lng: center.lng},
    zoom: 15.2,
    height: 180,
    markers,
  };
  if (chosen) {
    map.focus = chosen.id;
    map.callout = calloutFor(chosen, state.user);
  }
  return map;
}

/**
 * @param {MealState} state
 * @returns {Result}
 */
function homeResult(state) {
  const chosen = state.lastId ? merchantById(state.lastId) : null;
  const nodes = [];
  if (chosen) {
    /** @type {any} */
    const hero = {
      type: "hero",
      id: "result",
      eyebrow: "今日饭签",
      title: truncate(chosen.name, 80),
      subtitle: joinParts([chosen.kind, chosen.area]),
      style: "overlay",
      bleed: true,
      animate: true,
      actions: [
        {
          id: "accept",
          label: "就吃这家",
          actionId: "openChosen",
          style: "primary",
        },
        {
          id: "again",
          label: "换一签",
          actionId: "draw",
          style: "secondary",
        },
      ],
    };
    const heroUrl = heroImage(chosen);
    if (heroUrl) hero.image = heroUrl;
    if (chosen.address) hero.caption = truncate(chosen.address, 120);
    nodes.push(hero);
    const stats = [];
    if (chosen.rating !== null) {
      stats.push({label: "评分", value: ratingText(chosen)});
    }
    if (chosen.price !== null) {
      stats.push({label: "人均", value: priceText(chosen)});
    }
    const distance = distanceText(chosen, state.user);
    if (distance) stats.push({label: "距离", value: distance});
    if (stats.length) {
      nodes.push({type: "stats", id: "result-stats", items: stats});
    }
    const walk = walkText(chosen, state.user);
    if (walk) {
      nodes.push({
        type: "text",
        id: "walk",
        text: walk,
        style: "caption",
        tone: "muted",
        align: "center",
      });
    }
  } else {
    nodes.push({
      type: "hero",
      id: "result",
      eyebrow: "今日饭签",
      title: "让命运替你决定",
      subtitle: "从附近 " + MERCHANTS.length + " 家店里随机挑一家。",
      style: "paper",
      actions: [
        {id: "draw", label: "抽一签", actionId: "draw", style: "primary"},
      ],
    });
  }
  const nearby = nearbyMerchants(state.user);
  nodes.push({
    type: "section",
    id: "map-title",
    title: "附近地图",
    trailing: state.user ? "点标记看详情" : "武大周边",
  });
  nodes.push(nearbyMap(state, chosen, nearby));
  nodes.push({
    type: "section",
    id: "nearby-title",
    title: "附近推荐",
    trailing: state.user ? "按距离排序" : "武大周边",
  });
  nodes.push({
    type: "catalog",
    id: "nearby-catalog",
    search: false,
    variant: "photo",
    imageSize: 64,
    emptyText: "附近还没有收录商家",
    items: nearby.map((merchant) =>
      merchantItem(merchant, state.user, false),
    ),
  });
  return {
    state,
    view: {
      title: "今天吃什么",
      appearance: "ember",
      entrance: "fade",
      tabs: VIEW_TABS,
      nodes,
    },
  };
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
      title: "今天吃什么",
      layout: "fill",
      appearance: "ember",
      entrance: "fade",
      tabs: VIEW_TABS,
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
      title: "今天吃什么",
      layout: "fill",
      appearance: "ember",
      entrance: "fade",
      tabs: VIEW_TABS,
      nodes: [
        {
          type: "catalog",
          id: "merchant-catalog",
          caption: "共 " + MERCHANTS.length + " 家",
          searchPlaceholder: "搜索餐馆、菜系或地点",
          emptyText: "没有找到匹配的商家",
          variant: "photo",
          imageSize: 64,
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
  const nodes = [];
  /** @type {any} */
  const hero = {
    type: "hero",
    id: "detail-hero",
    eyebrow: merchant.area,
    title: truncate(merchant.name, 80),
    subtitle: merchant.kind,
    style: "overlay",
    bleed: true,
  };
  const heroUrl = heroImage(merchant);
  if (heroUrl) hero.image = heroUrl;
  if (merchant.address) hero.caption = truncate(merchant.address, 120);
  nodes.push(hero);

  const stats = [];
  if (merchant.rating !== null) {
    stats.push({label: "评分", value: ratingText(merchant)});
  }
  if (merchant.price !== null) {
    stats.push({label: "人均", value: priceText(merchant)});
  }
  const distance = distanceText(merchant, user);
  if (distance) stats.push({label: "距离", value: distance});
  if (stats.length) {
    nodes.push({type: "stats", id: "detail-stats", items: stats});
  }

  const walk = walkText(merchant, user);
  if (walk) {
    nodes.push({
      type: "text",
      id: "walk",
      text: walk,
      style: "caption",
      tone: "muted",
      align: "center",
    });
  }

  if (merchant.tags.length) {
    nodes.push({
      type: "chips",
      id: "tags",
      items: merchant.tags.slice(0, 6),
      tone: "accent",
    });
  }

  if (merchant.address || merchant.hours || merchant.phone) {
    nodes.push({
      type: "section",
      id: "detail-info-title",
      title: "商家信息",
    });
    const info = [];
    if (merchant.address) {
      info.push({
        type: "text",
        id: "address",
        text: merchant.address,
        selectable: true,
      });
    }
    if (merchant.hours) {
      info.push({
        type: "text",
        id: "hours",
        text: "营业时间  " + merchant.hours,
        style: "label",
        tone: "muted",
        selectable: true,
      });
    }
    if (merchant.phone) {
      info.push({
        type: "text",
        id: "phone",
        text: "电话  " + merchant.phone,
        style: "label",
        tone: "muted",
        selectable: true,
      });
    }
    nodes.push({type: "card", id: "detail-info", children: info});
  }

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
  nodes.push(map);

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
  return {
    state: {id: merchant.id},
    view: {
      title: truncate(merchant.name, 64),
      appearance: "ember",
      entrance: "fade",
      nodes,
    },
  };
}

/** @returns {Result} */
function missingDetail() {
  return {
    state: null,
    view: {
      title: "商家详情",
      appearance: "ember",
      entrance: "fade",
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

/**
 * @param {string} excludedId
 * @param {Point|null} user
 * @returns {Merchant}
 */
function drawMerchant(excludedId, user) {
  let pool = drawPool(user);
  if (excludedId && pool.length > 1) {
    const filtered = pool.filter((merchant) => merchant.id !== excludedId);
    if (filtered.length) pool = filtered;
  }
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
  apiVersion: 4,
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
        const chosen = drawMerchant(state.lastId, state.user);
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
        const chosen = drawMerchant(state.lastId, state.user);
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
        const user = await readUser(context);
        const chosen = drawMerchant(merchant.id, user);
        await context.host.openView("home", {focus: chosen.id});
        return detailResult(merchant, user);
      }
      throw new Error("INVALID_INPUT");
    }
    throw new Error("INVALID_INPUT");
  },
};
