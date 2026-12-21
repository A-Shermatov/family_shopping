/** Shapes returned by the backend API (/api/v1). */

export interface Tokens {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  user_id: number;
}

export interface Me {
  id: number;
  phone: string;
  email: string | null;
  name: string;
  avatar_url: string | null;
  theme: 'system' | 'light' | 'dark';
  is_platform_admin: boolean;
  created_at: string;
}

export interface ListResponse<T> {
  items: T[];
  total: number;
}

export interface CurrencyTotal {
  currency: string;
  total: string;
  count: number;
  circles: number;
}

export interface PlatformStats {
  period_days: number;
  users_total: number;
  users_new: number;
  users_blocked: number;
  circles_active: number;
  circles_new: number;
  items_created: number;
  items_purchased: number;
  expenses_count: number;
  dau: number;
  mau: number;
  expenses_by_currency: CurrencyTotal[];
  registrations: { day: string; count: number }[];
}

export interface AdminUser {
  id: number;
  phone: string;
  email: string | null;
  name: string;
  /** null — не указан. */
  gender?: 'male' | 'female' | null;
  avatar_url: string | null;
  is_platform_admin: boolean;
  is_blocked: boolean;
  blocked_reason: string | null;
  last_seen_at: string | null;
  created_at: string;
  circles_count: number;
}

export interface AdminMembership {
  circle_id: number;
  name: string;
  is_archived: boolean;
  role: 'owner' | 'admin' | 'member';
  can_view_reports: boolean;
  blocked_until: string | null;
}

export interface AdminUserDetail extends AdminUser {
  circles: AdminMembership[];
}

export interface AdminCircle {
  id: number;
  name: string;
  currency: string;
  owner_id: number;
  is_archived: boolean;
  members_count: number;
  created_at: string;
}

export interface PersonRef {
  id: number;
  display_name: string;
  name: string;
  alias: string | null;
  avatar_url: string | null;
  gender?: 'male' | 'female' | null;
}

export interface AdminCircleMember {
  user_id: number;
  role: 'owner' | 'admin' | 'member';
  can_view_reports: boolean | number;
  blocked_until: string | null;
  blocked_reason: string | null;
  joined_at: string;
  user: PersonRef | null;
}

export interface Category {
  id: number;
  circle_id: number | null;
  name: string;
  item_type: 'product' | 'service' | 'both';
  color: string | null;
  icon: string | null;
  sort_order: number;
  is_archived: boolean | number;
}

export interface PlatformSettings {
  max_circle_members: number;
  max_circles_per_user: number;
  receipts_enabled: boolean;
  export_enabled: boolean;
}

export interface AuditEntry {
  id: number;
  admin_user_id: number;
  action: string;
  target_type: string;
  target_id: number | null;
  payload: Record<string, unknown> | null;
  ip_address: string | null;
  created_at: string;
}

// --- app design (backend-driven UI) ---

export interface ThemeRadius {
  card: number;
  field: number;
  button: number;
  sheet: number;
}

/** Two colours and a CSS angle (0 = bottom to top, 90 = left to right). */
export interface UiGradient {
  from: string;
  to: string;
  angle?: number;
}

export interface ThemeDoc {
  font: string;
  radius: ThemeRadius;
  colors: { light: Record<string, string>; dark: Record<string, string> };
  /** Colours drawn as a gradient; for now only `hero`. */
  gradients?: { light: Record<string, UiGradient>; dark: Record<string, UiGradient> };
}

export type UiAction =
  | { type: 'navigate'; route: string }
  | { type: 'sheet'; name: string }
  | { type: 'open_url'; url: string };

export interface UiBlock {
  id: string;
  type: string;
  props?: Record<string, unknown>;
  action?: UiAction | null;
  show?: {
    from?: string | null;
    to?: string | null;
    roles?: string[] | null;
    circle_kinds?: string[] | null;
    new_users_days?: number | null;
  } | null;
}

export interface UiFab {
  label: string;
  icon?: string | null;
  style?: 'primary' | 'secondary';
  action: UiAction;
}

export interface UiScreen {
  blocks: UiBlock[];
  fab: UiFab[];
}

export interface UiNavTab {
  tab: string;
  label: string;
  icon?: string | null;
}

export interface UiNav {
  personal?: UiNavTab[] | null;
  family?: UiNavTab[] | null;
}

export interface UiNotice {
  text: string;
  tone: string;
  from?: string | null;
  to?: string | null;
  dismissible: boolean;
}

export interface UiAppUpdate {
  min_build: number | null;
  recommended_build: number | null;
  url: string;
  text: string | null;
}

export interface UiAnnouncement {
  id: string;
  title: string;
  text: string;
  button?: string | null;
  action?: { type: 'navigate'; route: string } | { type: 'open_url'; url: string } | null;
  show?: { from?: string | null; to?: string | null } | null;
  image?: string | null;
}

export interface UiQuickDefault {
  title: string;
  amount: string;
  category: string | null;
}

/** «Тексты и прочее»: everything besides the look. */
export interface UiContent {
  texts: Record<string, string>;
  notice: UiNotice | null;
  app_update: UiAppUpdate | null;
  announcement: UiAnnouncement | null;
  quick_defaults: UiQuickDefault[];
}

export interface UiBody extends Partial<UiContent> {
  theme: ThemeDoc;
  screens?: Record<string, UiScreen>;
  nav?: UiNav | null;
  link_domains?: string[];
}

export interface UiVersion {
  id: number;
  status: 'draft' | 'published' | 'archived';
  revision: number | null;
  schema_version: number;
  body: UiBody;
  note: string | null;
  created_by: number | null;
  created_at: string;
  updated_at: string;
  published_by: number | null;
  published_at: string | null;
  /** Only in the answer to a save or publication: how many open apps were told at once. */
  delivered?: number | null;
}

export interface UiMeta {
  schema_version: number;
  fonts: string[];
  color_tokens: string[];
  defaults: { light: Record<string, string>; dark: Record<string, string> };
  radius_defaults: ThemeRadius;
  block_types: string[];
  routes: string[];
  sheets: string[];
  tones: string[];
  icons: string[];
  screen_defaults: Record<string, UiScreen>;
  nav_defaults: { personal: UiNavTab[]; family: UiNavTab[] };
  text_keys?: string[];
  personal_categories?: string[];
  json_schema: unknown;
}

/** Views and taps of one banner (or the announcement) over the chosen days. */
export interface UiStat {
  screen: string;
  block_id: string;
  views: number;
  taps: number;
}
