/** SPI v1/v2. Types describe data; the host validates every boundary at runtime. */
export type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
export type Permission = 'storage.self' | 'network.https' | 'schoolTimetable.read' | 'location.read';
export type ContributionSlot = 'campusCard';
export type PluginIcon = 'timer' | 'tune' | 'home' | 'list' | 'forum' | 'school' | 'settings' | 'book' | 'calendar' | 'star' | 'code' | 'cloud' | 'chart' | 'info';
export type PluginColor = 'sky' | 'blue' | 'green' | 'amber' | 'purple' | 'pink' | 'slate';
export interface Contribution {
  id: string;
  slot: ContributionSlot;
  /** 1..64 UTF-16 code units. */
  title: string;
  icon: PluginIcon;
  viewId: string;
  allowedViews: string[];
  size?: 'small' | 'wide' | null;
  color?: PluginColor | null;
}
export type ConfigField =
  // key: /^[a-zA-Z][a-zA-Z0-9_]{0,47}$/; labels/option values: 1..128 UTF-16 units.
  // choice options: 1..100; text maxLength counts UTF-16 units (1..4096).
  | { key: string; type: 'text'; label: string; default: string; maxLength: number }
  | { key: string; type: 'number'; label: string; default: number; min: number; max: number }
  | { key: string; type: 'boolean'; label: string; default: boolean }
  | { key: string; type: 'choice'; label: string; default: string; options: { value: string; label: string }[] };
export interface AiToolDeclaration {
  /** Local ID, /^[a-z][a-z0-9_-]{0,47}$/. */
  id: string;
  /** 1..64 UTF-16 code units. */
  title: string;
  /** 1..500 UTF-16 code units. */
  description: string;
  /** JSON Schema object for the arguments; defaults to an empty object schema. */
  input?: { [key: string]: Json };
  /** Defaults to true. Write tools also require the user to opt in on the host. */
  readOnly?: boolean;
  /** 1000..60000, defaults to 15000. */
  timeoutMs?: number;
}
export interface PluginManifest {
  schemaVersion: 1;
  id: string;
  /** 1..128 UTF-16 code units. */
  name: string;
  /** major.minor.patch without leading zeros, at most 32 characters. */
  version: string;
  /** 1 keeps the original contract; 2 adds map/catalog/actions, fill layout and location.read; 3 adds aiTools; 4 adds styled views. */
  apiVersion: 1 | 2 | 3 | 4;
  entry: 'main.js';
  /** 1..2000 UTF-16 code units; author/license each 1..128. */
  description: string;
  author: string;
  license: string;
  permissions: Permission[];
  /** At most 16 canonical exact DNS hosts; alphabetic TLD, 2..63 characters. */
  networkHosts: string[];
  /** 1..32 unique local view IDs. */
  views: string[];
  contributions: Contribution[];
  /** At most 32 unique fields. */
  config: ConfigField[];
  /** apiVersion 3 only. At most 16 AI-native tool declarations. */
  aiTools?: AiToolDeclaration[];
}
export interface LocationFix {
  latitude: number;
  longitude: number;
  accuracyMeters: number;
}
export interface HostApi {
  storage: {
    get(key: string): Promise<Json>;
    set(key: string, value: Json): Promise<void>;
    remove(key: string): Promise<void>;
  };
  http: {
    request(request: { url: string; method: 'GET' | 'POST'; headers?: { [key: string]: string }; body?: string }):
      Promise<{ status: number; headers: { [key: string]: string }; body: string }>;
  };
  /** Requires location.read. Foreground only; null when unavailable or denied. */
  location: {
    get(): Promise<LocationFix | null>;
  };
  /** Requires schoolTimetable.read and WHU login; onAction only, local imported snapshot. */
  schoolTimetable: {
    listTimetables(): Promise<{ id: string; name: string; termLabel: string }[]>;
    getCourses(query: { timetableId: string; offset?: number; limit?: number }): Promise<{
      total: number; items: { id: string; title: string; location: string; instructor: string; startAt: string | null; endAt: string | null }[];
    }>;
  };
  /** `state` (apiVersion 2) becomes the initial render state of the pushed view, up to 64 KiB. */
  openView(viewId: string, state?: Json): Promise<void>;
  log(level: 'debug' | 'info' | 'warn' | 'error', message: string): void;
}
export interface PluginContext {
  pluginId: string;
  contributionId: string;
  viewId: string;
  locale: 'zh' | 'en';
  theme: 'light' | 'dark';
  config: { [key: string]: Json };
  host: HostApi;
}
export interface RenderRequest { state: Json }
export interface ActionRequest {
  actionId: string;
  input: { [fieldId: string]: Json };
  state: Json;
  /** Catalog row or map marker id when the action was triggered from one. */
  target?: string;
}
export interface PluginResult { state: Json; view: PluginView }
export interface AiToolRequest {
  name: string;
  arguments: { [key: string]: Json };
}
export interface LuotopiaPlugin {
  apiVersion: 1 | 2 | 3;
  activate?(context: PluginContext): void | Promise<void>;
  render(request: RenderRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  onAction(request: ActionRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  /** apiVersion 3 only. Must return a JSON value that becomes the tool result. */
  aiTool?(request: AiToolRequest, context: PluginContext): Json | Promise<Json>;
  deactivate?(): void | Promise<void>;
}
export interface PluginView {
  title: string;
  nodes: ViewNode[];
  /** apiVersion 2 only. `fill` makes the map expand and keeps the other nodes at the bottom. */
  layout?: 'scroll' | 'fill';
  /** apiVersion 4 only. Controlled visual preset; plugins cannot inject arbitrary styles. */
  appearance?: 'plain' | 'paper' | 'ember';
  /** apiVersion 4 only. `fade` plays a 240ms entrance when the view changes. */
  entrance?: 'none' | 'fade';
  /** apiVersion 4 only. Constrains the scrolling content column, 320..900 px. */
  maxWidth?: number;
  /** apiVersion 4 only. App-style top tab bar; each viewId must be one of `views`. */
  tabs?: { label: string; viewId: string }[];
}
export interface ActionButton {
  id: string;
  label: string;
  actionId: string;
  style?: 'primary' | 'secondary' | 'ghost' | 'destructive';
  /** apiVersion 4 only. Copies this text instead of dispatching `actionId`. */
  copyText?: string;
}
export interface LatLng {
  /** WGS-84 latitude, -90..90. */
  lat: number;
  /** WGS-84 longitude, -180..180. */
  lng: number;
}
export interface MapMarker {
  id: string;
  position: LatLng;
  /** 1..64 UTF-16 code units. */
  title: string;
  /** `user` draws the blue location dot; at most one per map. */
  kind?: 'default' | 'user';
  color?: PluginColor;
  /** HTTPS image badge; its host must be declared in networkHosts. */
  image?: string;
  /** Clicking the marker triggers this action with `target` set to the marker id. */
  actionId?: string;
}
export interface MapSpotlight {
  /** 2..200 unique marker ids to cycle through. */
  candidates: string[];
  selected: string;
  /** 600..4000 ms. */
  durationMs: number;
}
export interface MapCallout {
  markerId: string;
  /** 1..64 UTF-16 code units. */
  title: string;
  /** At most 4 lines, each at most 120 UTF-16 code units. */
  lines?: string[];
  style?: 'comic' | 'plain';
  accent?: PluginColor;
}
export interface MapNode {
  type: 'map';
  id: string;
  center: LatLng;
  /** 3..19. */
  zoom: number;
  /** 160..800; required in `scroll` layout and ignored in `fill`. */
  height?: number;
  markers: MapMarker[];
  focus?: string;
  spotlight?: MapSpotlight;
  callout?: MapCallout;
}
export interface CatalogFilter {
  id: string;
  /** 1..32 UTF-16 code units. */
  label: string;
  /** Defaults to true. */
  multi?: boolean;
  options: { value: string; label: string }[];
}
export interface CatalogItem {
  id: string;
  /** 1..80 UTF-16 code units. */
  title: string;
  subtitle?: string;
  meta?: string;
  tag?: string;
  /** Extra space-separated search terms. */
  keywords?: string;
  facets?: { [filterId: string]: string | string[] };
  /** HTTPS avatar image; its host must be declared in networkHosts. */
  image?: string;
  actionId?: string;
}
export interface CatalogNode {
  type: 'catalog';
  id: string;
  /** Optional muted line above the search field. */
  caption?: string;
  searchPlaceholder?: string;
  emptyText?: string;
  /** Set to false to hide the search field and filters stay available. Defaults to true. */
  search?: boolean;
  /** Highlights one row, e.g. the current selection. */
  selectedId?: string;
  /** apiVersion 4 only. Row treatment preset. */
  variant?: 'plain' | 'editorial' | 'photo';
  /** apiVersion 4 only. Image edge length in logical pixels, 36..72. */
  imageSize?: number;
  items: CatalogItem[];
  filters?: CatalogFilter[];
}
export interface ActionsNode {
  type: 'actions';
  id: string;
  buttons: ActionButton[];
}
export interface TextNode {
  type: 'text';
  id: string;
  text: string;
  tone?: 'normal' | 'muted' | 'error';
  /** Typographic level. Defaults to body text. */
  style?: 'title' | 'subtitle' | 'caption' | 'quote' | 'serif' | 'serifTitle' | 'label' | 'numeric';
  /** apiVersion 4 only. */
  align?: 'left' | 'center';
  /** apiVersion 4 only. Long-press / select text. */
  selectable?: boolean;
}
export interface CardNode {
  type: 'card';
  id: string;
  /** 1..24 nodes; cards cannot nest and cannot contain maps or catalogs. */
  children: ViewNode[];
}
export interface MediaNode {
  type: 'media';
  id: string;
  /** HTTPS image; its host must be declared in networkHosts. */
  image?: string;
  /** 1..80 UTF-16 code units. */
  title: string;
  subtitle?: string;
  caption?: string;
}
export interface HeroNode {
  type: 'hero';
  id: string;
  /** HTTPS image; its host must be declared in networkHosts. */
  image?: string;
  /** 1..32 UTF-16 code units. */
  eyebrow?: string;
  /** 1..80 UTF-16 code units. */
  title: string;
  subtitle?: string;
  caption?: string;
  /** `overlay` puts the title over the image; `paper` gives a tinted editorial card. */
  style?: 'plain' | 'overlay' | 'paper';
  /** apiVersion 4 only. Draws edge to edge, ignoring page padding. */
  bleed?: boolean;
  /** apiVersion 4 only. Cross-fades the hero content when it changes. */
  animate?: boolean;
  /** At most 3. `copyText` buttons copy instead of dispatching. */
  actions?: ActionButton[];
}

export interface StatsNode {
  type: 'stats';
  id: string;
  /** 1..4 items, each label 1..16 and value 1..32 UTF-16 code units. */
  items: { label: string; value: string }[];
}

export interface SectionNode {
  type: 'section';
  id: string;
  /** 1..64 UTF-16 code units. */
  title: string;
  /** 1..32 UTF-16 code units. */
  trailing?: string;
}

export interface ChipsNode {
  type: 'chips';
  id: string;
  /** 1..20 entries, each 1..32 UTF-16 code units. */
  items: string[];
  tone?: 'neutral' | 'accent';
}

export type ViewNode =
  | TextNode
  | { type: 'input'; id: string; label: string; value: string; maxLength: number; multiline?: boolean }
  | { type: 'number'; id: string; label: string; value: number; min: number; max: number }
  | { type: 'toggle'; id: string; label: string; value: boolean }
  | { type: 'select'; id: string; label: string; value: string; options: { value: string; label: string }[] }
  | { type: 'button'; id: string; label: string; actionId: string; style?: 'primary' | 'secondary' | 'ghost' | 'destructive'; copyText?: string }
  | { type: 'list'; id: string; items: { id: string; title: string; subtitle?: string }[] }
  | MapNode
  | CatalogNode
  | ActionsNode
  | CardNode
  | MediaNode
  | HeroNode
  | StatsNode
  | SectionNode
  | ChipsNode;
/** Host Promise rejections are Error objects whose message is the error code. */
export type PluginError = Error;
declare global { var luotopiaPlugin: LuotopiaPlugin }
