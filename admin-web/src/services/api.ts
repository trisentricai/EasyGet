// Backend origin — overridden at build time on deployed environments
// (Netlify sets VITE_API_URL=https://<render-service>.onrender.com).
const DEFAULT_ORIGIN =
  typeof window !== "undefined" && window.location.hostname.endsWith(".onvoroa.com")
    ? "https://easyget-api.onvoroa.com"
    : "http://localhost:8000";
const ORIGIN = (import.meta.env.VITE_API_URL || DEFAULT_ORIGIN).replace(/\/+$/, "");
const BASE = `${ORIGIN}/api/v1`;

export type Tokens = { access: string; refresh: string };

export type AdminUser = {
  id: number;
  email: string;
  first_name?: string;
  last_name?: string;
  role: string;
  is_staff?: boolean;
};

let on401: (() => void) | null = null;
export function setUnauthorizedHandler(fn: () => void) {
  on401 = fn;
}

export function getTokens(): Tokens | null {
  try {
    const raw = localStorage.getItem("eg-tokens");
    return raw ? (JSON.parse(raw) as Tokens) : null;
  } catch {
    return null;
  }
}

export function setTokens(t: Tokens | null) {
  if (t) localStorage.setItem("eg-tokens", JSON.stringify(t));
  else localStorage.removeItem("eg-tokens");
}

export class ApiError extends Error {
  status: number;
  payload: unknown;
  constructor(status: number, payload: unknown) {
    super(errorMessage(payload));
    this.status = status;
    this.payload = payload;
  }
}

export function errText(e: unknown, fallback = "Request failed"): string {
  if (e instanceof ApiError) return e.message;
  if (e instanceof Error) return e.message;
  return fallback;
}

function errorMessage(payload: unknown): string {
  if (payload && typeof payload === "object") {
    const err = (payload as { error?: { message?: string } }).error;
    if (err?.message) return err.message;
    const detail = (payload as { detail?: string }).detail;
    if (detail) return detail;
  }
  return "Request failed";
}

async function refreshTokens(): Promise<boolean> {
  const tokens = getTokens();
  if (!tokens?.refresh) return false;
  try {
    const res = await fetch(`${BASE}/auth/refresh/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ refresh: tokens.refresh }),
    });
    if (!res.ok) return false;
    const data = (await res.json()) as { access?: string };
    if (!data.access) return false;
    setTokens({ access: data.access, refresh: tokens.refresh });
    return true;
  } catch {
    return false;
  }
}

export async function api<T = unknown>(
  path: string,
  options: { method?: string; body?: unknown; form?: FormData } = {},
): Promise<T> {
  const doFetch = async () => {
    const tokens = getTokens();
    const headers: Record<string, string> = {};
    if (tokens?.access) headers.Authorization = `Bearer ${tokens.access}`;
    let body: BodyInit | undefined;
    if (options.form) {
      body = options.form;
    } else if (options.body !== undefined) {
      headers["Content-Type"] = "application/json";
      body = JSON.stringify(options.body);
    }
    return fetch(`${BASE}${path}`, {
      method: options.method ?? "GET",
      headers,
      body,
    });
  };

  let res = await doFetch();
  if (res.status === 401 && (await refreshTokens())) {
    res = await doFetch();
  }
  if (res.status === 401 && on401) {
    setTokens(null);
    on401();
  }
  if (res.status === 204) return undefined as T;

  let payload: unknown = null;
  try {
    payload = await res.json();
  } catch {
    /* non-JSON */
  }
  if (!res.ok) throw new ApiError(res.status, payload);
  return payload as T;
}

/* ---------------- Auth ---------------- */

export type LoginResponse = {
  access: string;
  refresh: string;
  user: AdminUser;
};

export async function login(email: string, password: string) {
  return api<LoginResponse>("/auth/login/", {
    method: "POST",
    body: { email, password },
  });
}

export async function logout(refresh: string) {
  return api("/auth/logout/", { method: "POST", body: { refresh } });
}

/* ---------------- Dashboard ---------------- */

export type AdminSummary = {
  users: { total: number; today: number; week: number };
  orders: { total: number; today: number; week: number; pending: number };
  revenue: { today: string | number; week: string | number };
  products: { total: number; low_stock: number };
};

export const getSummary = () => api<AdminSummary>("/admin/dashboard/");

/* ---------------- Analytics ---------------- */

export type AnalyticsTopProduct = {
  name: string;
  variant: string;
  sku: string;
  quantity: number;
  revenue: number;
};

export type AnalyticsRevenueTrendPoint = {
  date: string;
  revenue: number;
  orders: number;
};

export type AnalyticsCategory = {
  name: string;
  slug: string;
  revenue: number;
  quantity: number;
};

export type AnalyticsResponse = {
  total_revenue: number;
  avg_order_value: number;
  mom_growth: number;
  total_orders: number;
  top_products: AnalyticsTopProduct[];
  revenue_trend: AnalyticsRevenueTrendPoint[];
  top_categories: AnalyticsCategory[];
};

export const getAnalytics = () => api<AnalyticsResponse>("/analytics/dashboard/analytics/");

/* ---------------- Categories ---------------- */

export type Category = {
  id: number;
  name: string;
  slug: string;
  description: string;
  is_active: boolean;
  sort_order: number;
  product_count: number;
  is_subcategory: boolean;
  /** Category icon path (relative) or absolute URL; null when none uploaded. */
  icon: string | null;
};

export const listCategories = () => api<{ results: Category[] } | Category[]>("/categories/");

export async function createCategory(body: Partial<Category>) {
  return api<Category>("/categories/", { method: "POST", body });
}

export async function updateCategory(slug: string, body: Partial<Category>) {
  return api<Category>(`/categories/${slug}/`, { method: "PATCH", body });
}

export async function deleteCategory(slug: string) {
  return api<void>(`/categories/${slug}/`, { method: "DELETE" });
}

export async function uploadCategoryIcon(slug: string, file: File | null) {
  if (file) {
    const fd = new FormData();
    fd.append("icon", file);
    return api<Category>(`/categories/${slug}/`, { method: "PATCH", form: fd });
  }
  return api<Category>(`/categories/${slug}/`, { method: "PATCH", body: { icon: null } });
}

/* ---------------- Users (staff only) ---------------- */

export type ManagedUser = {
  id: number;
  email: string;
  role: string;
  first_name: string;
  last_name: string;
  phone: string;
  is_email_verified: boolean;
  is_active?: boolean;
};

export const listUsers = () =>
  api<{ results: ManagedUser[] } | ManagedUser[]>("/admin/users/");

export async function createUser(body: Record<string, unknown>) {
  return api<ManagedUser>("/admin/users/", { method: "POST", body });
}

export async function updateUser(id: number, body: Record<string, unknown>) {
  return api<ManagedUser>(`/admin/users/${id}/`, { method: "PATCH", body });
}

/* ---------------- Products ---------------- */

export type Product = {
  id: number;
  name: string;
  slug: string;
  category: { id: number; name: string; slug: string };
  brand: string;
  description?: string;
  mrp: string | null;
  base_price: string | null;
  is_featured: boolean;
  is_active: boolean;
  is_demo: boolean;
  tags?: string;
  /** False when no qty > 0 sits in an active store (detail still opens). */
  in_stock?: boolean | null;
  variants?: Array<{
    id: number;
    name: string;
    sku?: string;
    price: string;
    is_active?: boolean;
    in_stock?: boolean | null;
    stock_quantity?: number | null;
  }>;
};

/** Display knobs every rendered image carries (focal point, scale, hover). */
export type ImageEffect = "none" | "zoom" | "pan" | "grayscale";

export type ImageDisplay = {
  align_x: number;
  align_y: number;
  zoom: number;
  effect: ImageEffect;
  transition_ms: number;
};

export const DEFAULT_IMAGE_DISPLAY: ImageDisplay = {
  align_x: 50,
  align_y: 50,
  zoom: 1,
  effect: "none",
  transition_ms: 400,
};

export const EFFECT_LABELS: Record<ImageEffect, string> = {
  none: "None (static)",
  zoom: "Zoom on hover",
  pan: "Pan on hover",
  grayscale: "Grayscale → color",
};

export function toImageDisplay(v: Partial<ImageDisplay> | null | undefined): ImageDisplay {
  return { ...DEFAULT_IMAGE_DISPLAY, ...(v ?? {}) };
}

export type ProductImage = {
  id: number;
  image: string | null;
  caption: string;
  is_primary: boolean;
  sort_order: number;
} & ImageDisplay;

export type ProductDetail = Product & {
  images: ProductImage[];
  variants: Array<{
    id: number;
    name: string;
    sku?: string;
    price: string;
    is_active?: boolean;
    in_stock?: boolean | null;
    stock_quantity?: number | null;
  }>;
};

export function listProducts(params: Record<string, string> = {}) {
  const qs = new URLSearchParams(params).toString();
  return api<{ count: number; next: string | null; results: Product[] } | Product[]>(
    `/products/${qs ? `?${qs}` : ""}`,
  );
}

/** Fetch every page (20/page — the server's max) — for internal tools like the
 *  products table and the storefront item picker that need the full catalog. */
export async function listAllProducts(
  params: Record<string, string> = {},
  maxPages = 50,
): Promise<Product[]> {
  const out: Product[] = [];
  let page = 1;
  for (;;) {
    const res = await listProducts({ ...params, page: String(page), page_size: "20" });
    const items = Array.isArray(res) ? res : res.results;
    out.push(...items);
    const hasNext = !Array.isArray(res) && res.next;
    if (!hasNext || page >= maxPages) break;
    page += 1;
  }
  return out;
}

export async function createProduct(body: Record<string, unknown>) {
  return api<Product>("/products/", { method: "POST", body });
}

export async function updateProduct(slug: string, body: Record<string, unknown>) {
  return api<Product>(`/products/${slug}/`, { method: "PATCH", body });
}

export async function deleteProduct(slug: string) {
  return api<void>(`/products/${slug}/`, { method: "DELETE" });
}

export async function getProduct(slug: string) {
  return api<ProductDetail>(`/products/${slug}/`);
}

export async function uploadProductImage(slug: string, file: File) {
  const fd = new FormData();
  fd.append("image", file);
  return api<ProductImage>(`/products/${slug}/images/`, { method: "POST", form: fd });
}

export async function setPrimaryProductImage(id: number) {
  return api<ProductImage>(`/products/images/${id}/`, {
    method: "PATCH",
    body: { is_primary: true },
  });
}

/** Edit caption / align / zoom / effect (partial — send only what changed). */
export async function updateProductImage(id: number, body: Record<string, unknown>) {
  return api<ProductImage>(`/products/images/${id}/`, { method: "PATCH", body });
}

export async function deleteProductImage(id: number) {
  return api<void>(`/products/images/${id}/`, { method: "DELETE" });
}

export async function bulkUpdateProducts(body: {
  product_ids: number[];
  action: "increase_percent" | "decrease_percent" | "set_flat" | "set_stock";
  value: number;
}) {
  return api<{ updated: number; message: string }>("/products/bulk_update/", {
    method: "POST",
    body,
  });
}

export async function exportProductsCsv(): Promise<Blob> {
  const response = await fetch(`${BASE}/products/export_csv/`, {
    headers: { Authorization: `Bearer ${getTokens()?.access}` },
  });
  if (!response.ok) throw new Error("Failed to export CSV");
  return response.blob();
}

export async function importProductsCsv(file: File) {
  const formData = new FormData();
  formData.append("file", file);
  return api<{ created: number; updated: number; errors: string[] }>("/products/import_csv/", {
    method: "POST",
    form: formData,
  });
}

/** Resolve a stored media value (URL, /media/... or bare relative path). */
export function mediaSrc(value: string | null | undefined): string | null {
  if (!value) return null;
  if (value.startsWith("http") || value.startsWith("data:")) return value;
  return `${ORIGIN}${value.startsWith("/") ? "" : "/media/"}${value}`;
}

/* ---------------- Storefront ---------------- */

export type SectionItem = {
  id: number;
  item_type: "PRODUCT" | "CATEGORY" | "CUSTOM";
  product: number | null;
  product_name: string | null;
  product_price: string | null;
  category: number | null;
  category_name: string | null;
  caption: string;
  config: Record<string, unknown>;
  position: number;
};

export type StoreSection = {
  id: number;
  section_type:
    | "HERO"
    | "BANNER"
    | "CATEGORY_GRID"
    | "PRODUCT_ROW"
    | "IMAGE_GALLERY"
    | "RICH_TEXT";
  title: string;
  subtitle: string;
  config: { columns?: number; size?: "sm" | "md" | "lg"; effects?: Record<string, unknown>; placeholder?: string; category_style?: string; hero_layout?: string; hero_overlay?: string } & Record<string, unknown>;
      position: number;
      is_active: boolean;
      image: string | null;
      items: SectionItem[];
    } & ImageDisplay;

export type Theme = {
  primary_color: string;
  secondary_color: string;
  background_color: string;
  font_family: string;
  button_style: "ROUNDED" | "SQUARE" | "PILL";
  effects: Record<string, unknown>;
  enable_glassmorphism?: boolean;
  glass_blur_intensity?: number;
  mobile_default_theme?: "SYSTEM" | "LIGHT" | "DARK";
};

export function getStoreSlug(): string {
  return localStorage.getItem("eg-store") || "easyget";
}

export function setStoreSlug(slug: string) {
  localStorage.setItem("eg-store", slug);
}

export const getStorefront = (slug: string) =>
  api<{ store: Record<string, string>; theme: Theme | null; sections: StoreSection[] }>(
    `/storefront/${slug}/`,
  );

export const getSections = (slug: string) => api<StoreSection[]>(`/storefront/${slug}/sections/`);

export const getTheme = (slug: string) => api<Theme>(`/storefront/${slug}/theme/`);

export const createSection = (slug: string, body: Record<string, unknown>) =>
  api<StoreSection>(`/storefront/${slug}/sections/`, { method: "POST", body });

export const updateSection = (id: number, body: Record<string, unknown> | FormData) =>
  body instanceof FormData
    ? api<StoreSection>(`/storefront/sections/${id}/`, { method: "PATCH", form: body })
    : api<StoreSection>(`/storefront/sections/${id}/`, { method: "PATCH", body });

export const deleteSection = (id: number) =>
  api<void>(`/storefront/sections/${id}/`, { method: "DELETE" });

/* ---------------- Announcement ticker (SystemConfig key "ticker") ---------------- */

export type TickerConfig = {
  items: string[];
  speed: number;
  color: string;
  bg: string;
  symbol: string;
  fontSize: number;
  radius: number;
};

type SystemConfigRow = {
  id: number;
  key: string;
  value: string;
  config_type: string;
  is_public: boolean;
};

async function listConfigs(): Promise<SystemConfigRow[]> {
  const res = await api<{ results: SystemConfigRow[] } | SystemConfigRow[]>("/admin/config/");
  return Array.isArray(res) ? res : res.results;
}

/** Read the ticker config (null when never configured — the app falls back). */
export async function getTickerConfig(): Promise<{ id: number; config: TickerConfig } | null> {
  const rows = await listConfigs();
  const row = rows.find((r) => r.key === "ticker");
  if (!row) return null;
  try {
    return { id: row.id, config: JSON.parse(row.value) as TickerConfig };
  } catch {
    return { id: row.id, config: null as unknown as TickerConfig };
  }
}

/** Create-or-update the ticker config (always JSON, always public). */
export async function saveTickerConfig(id: number | null, config: TickerConfig): Promise<number> {
  const body = {
    key: "ticker",
    value: JSON.stringify(config),
    config_type: "JSON",
    is_public: true,
    description: "Announcement bar: items + style, rendered from the platform storefront payload.",
  };
  if (id === null) {
    const created = await api<SystemConfigRow>("/admin/config/", { method: "POST", body });
    return created.id;
  }
  await api<SystemConfigRow>(`/admin/config/${id}/`, { method: "PATCH", body });
  return id;
}

export const reorderSections = (slug: string, order: number[]) =>
  api<StoreSection[]>(`/storefront/${slug}/sections/reorder/`, {
    method: "POST",
    body: { order },
  });

export const createItem = (sectionId: number, body: Record<string, unknown>) =>
  api<SectionItem>(`/storefront/sections/${sectionId}/items/`, { method: "POST", body });

export const updateItem = (id: number, body: Record<string, unknown>) =>
  api<SectionItem>(`/storefront/items/${id}/`, { method: "PATCH", body });

export const deleteItem = (id: number) =>
  api<void>(`/storefront/items/${id}/`, { method: "DELETE" });

export const reorderItems = (sectionId: number, order: number[]) =>
  api<SectionItem[]>(`/storefront/sections/${sectionId}/items/reorder/`, {
    method: "POST",
    body: { order },
  });

export const updateTheme = (slug: string, body: Partial<Theme>) =>
  api<Theme>(`/storefront/${slug}/theme/`, { method: "PATCH", body });

export const listStores = () =>
  api<{ results: { id: number; name: string; slug: string; is_active: boolean; is_platform?: boolean }[] } | { id: number; name: string; slug: string; is_active: boolean; is_platform?: boolean }[]>("/stores/");

/* ---------------- Orders (fulfilment queue) ---------------- */

export type OrderItem = {
  id: number;
  product_name: string;
  variant_name: string;
  sku: string;
  unit_price: string;
  quantity: number;
  line_total: string;
};

export type OrderStatusEvent = {
  id: number;
  from_status: string;
  to_status: string;
  changed_by_email?: string;
  note: string;
  created_at: string;
};

export type Order = {
  id: string;
  order_number: string;
  store: string | null;
  store_name?: string;
  status: string;
  subtotal: string;
  delivery_fee: string;
  discount: string;
  total: string;
  item_count?: number;
  source?: "web" | "mobile_app" | "admin";
  delivery_address?: Record<string, unknown>;
  delivery_instructions?: string;
  estimated_delivery_at?: string | null;
  created_at: string;
};

export type OrderDetail = Order & {
  items: OrderItem[];
  status_history: OrderStatusEvent[];
  cancelled_at?: string | null;
  cancellation_reason?: string;
};

/** Next states the fulfilment UI may offer for a given status. */
export const NEXT_STATUS: Record<string, string[]> = {
  PENDING: ["CONFIRMED"],
  CONFIRMED: ["PREPARING"],
  PREPARING: ["READY"],
  READY: ["OUT_FOR_DELIVERY"],
  OUT_FOR_DELIVERY: ["DELIVERED"],
  DELIVERED: ["REFUNDED"],
};

export function listOrders() {
  return api<{ results: Order[] } | Order[]>("/orders/");
}

export const getOrder = (id: string) => api<OrderDetail>(`/orders/${id}/`);

export const updateOrderStatus = (id: string, status: string, note = "") =>
  api<OrderDetail>(`/orders/${id}/`, { method: "PATCH", body: { status, note } });

export const cancelOrder = (id: string, reason: string) =>
  api<OrderDetail>(`/orders/${id}/cancel/`, { method: "POST", body: { reason } });

/* ---------------- Delivery (manual-assignment v1) ---------------- */

export type DeliveryAssignment = {
  id: string;
  order: string;
  order_number: string;
  store_name?: string;
  agent: number;
  agent_email: string;
  status: string;
  note: string;
  assigned_at: string;
  accepted_at?: string | null;
  picked_up_at?: string | null;
  delivered_at?: string | null;
  cancelled_at?: string | null;
};

export type DeliveryAgent = {
  id: number;
  email: string;
  first_name: string;
  last_name: string;
};

export const NEXT_DELIVERY_STATUS: Record<string, string[]> = {
  ASSIGNED: ["ACCEPTED"],
  ACCEPTED: ["PICKED_UP"],
  PICKED_UP: ["OUT_FOR_DELIVERY"],
  OUT_FOR_DELIVERY: ["DELIVERED"],
};

export function listDeliveries() {
  return api<DeliveryAssignment[] | { results: DeliveryAssignment[] }>("/delivery/");
}

export function listAgents() {
  return api<DeliveryAgent[]>("/delivery/agents/");
}

export const assignDelivery = (order: string, agent: number, note = "") =>
  api<DeliveryAssignment>("/delivery/assign/", {
    method: "POST",
    body: { order, agent, note },
  });

export const advanceDelivery = (id: string, status: string, note = "") =>
  api<DeliveryAssignment>(`/delivery/${id}/advance/`, {
    method: "POST",
    body: { status, note },
  });


/* ---------------- Review moderation ---------------- */

export type AdminReview = {
  id: number;
  product_name: string;
  product_slug: string;
  rating: number;
  title: string;
  body: string;
  reviewer_name: string;
  user_email: string;
  is_verified_purchase: boolean;
  is_approved: boolean;
  created_at: string;
};

export function listReviews(approved?: boolean) {
  const qs = approved === undefined ? "" : `?approved=${approved}`;
  return api<AdminReview[]>(`/admin/reviews/${qs}`);
}

export const updateReview = (id: number, body: Partial<Pick<AdminReview, "is_approved">>) =>
  api<AdminReview>(`/admin/reviews/${id}/`, { method: "PATCH", body });

export const deleteReview = (id: number) =>
  api<void>(`/admin/reviews/${id}/`, { method: "DELETE" });
