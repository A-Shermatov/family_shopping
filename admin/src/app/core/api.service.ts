import { HttpClient, HttpErrorResponse, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

import {
  AdminCircle,
  AdminCircleMember,
  AdminUser,
  AdminUserDetail,
  AuditEntry,
  Category,
  ListResponse,
  PlatformSettings,
  PlatformStats,
  UiBody,
  UiMeta,
  UiStat,
  UiVersion,
} from './models';

export const API = '/api/v1';
const ADMIN = `${API}/platform-admin`;

type Query = Record<string, string | number | boolean | null | undefined>;

function params(query: Query): HttpParams {
  let p = new HttpParams();
  for (const [key, value] of Object.entries(query)) {
    if (value !== null && value !== undefined && value !== '') p = p.set(key, String(value));
  }
  return p;
}

/** Human-readable message from an API error (`{"error": {"code", "message"}}`). */
export function errorMessage(err: unknown): string {
  if (err instanceof HttpErrorResponse) {
    const body = err.error as { error?: { message?: string }; detail?: { msg?: string; loc?: (string | number)[] }[] } | null;
    if (body?.error?.message) return body.error.message;
    if (Array.isArray(body?.detail) && body.detail[0]?.msg) {
      // Validation errors: say where, e.g. "body.screens.personal_home.blocks.2.props.title".
      const where = (body.detail[0].loc ?? []).slice(1).join('.');
      return where ? `${body.detail[0].msg} (${where})` : body.detail[0].msg;
    }
    if (err.status === 0) return 'Нет связи с сервером';
    return `Ошибка сервера (${err.status})`;
  }
  return err instanceof Error ? err.message : String(err);
}

/** Typed wrappers over the platform-admin endpoints. All methods return promises. */
@Injectable({ providedIn: 'root' })
export class AdminApi {
  private readonly http = inject(HttpClient);

  private get<T>(url: string, query: Query = {}): Promise<T> {
    return firstValueFrom(this.http.get<T>(url, { params: params(query) }));
  }

  private post<T>(url: string, body: unknown = {}): Promise<T> {
    return firstValueFrom(this.http.post<T>(url, body));
  }

  private patch<T>(url: string, body: unknown): Promise<T> {
    return firstValueFrom(this.http.patch<T>(url, body));
  }

  private put<T>(url: string, body: unknown): Promise<T> {
    return firstValueFrom(this.http.put<T>(url, body));
  }

  private delete<T>(url: string): Promise<T> {
    return firstValueFrom(this.http.delete<T>(url));
  }

  stats(days: number) {
    return this.get<PlatformStats>(`${ADMIN}/stats`, { days });
  }

  // users
  users(query: { q?: string; status?: string | null; limit: number; offset: number }) {
    return this.get<ListResponse<AdminUser>>(`${ADMIN}/users`, query);
  }
  user(id: number) {
    return this.get<AdminUserDetail>(`${ADMIN}/users/${id}`);
  }
  blockUser(id: number, reason: string | null) {
    return this.post(`${ADMIN}/users/${id}/block`, { reason });
  }
  unblockUser(id: number) {
    return this.post(`${ADMIN}/users/${id}/unblock`);
  }
  resetSessions(id: number) {
    return this.post(`${ADMIN}/users/${id}/reset-sessions`);
  }
  resetPassword(id: number) {
    return this.post(`${ADMIN}/users/${id}/reset-password`);
  }
  temporaryPassword(id: number) {
    return this.post<{ password: string }>(`${ADMIN}/users/${id}/temporary-password`);
  }
  setPlatformAdmin(id: number, value: boolean) {
    return this.patch(`${ADMIN}/users/${id}/admin`, { is_platform_admin: value });
  }

  // circles
  circles(query: { q?: string; archived?: boolean | null; limit: number; offset: number }) {
    return this.get<ListResponse<AdminCircle>>(`${ADMIN}/circles`, query);
  }
  circleMembers(id: number) {
    return this.get<AdminCircleMember[]>(`${ADMIN}/circles/${id}/members`);
  }
  transferOwner(id: number, userId: number) {
    return this.post(`${ADMIN}/circles/${id}/transfer-owner`, { user_id: userId });
  }
  setArchived(id: number, archived: boolean) {
    return this.post(`${ADMIN}/circles/${id}/${archived ? 'archive' : 'unarchive'}`);
  }
  deleteCircle(id: number) {
    return this.delete(`${ADMIN}/circles/${id}`);
  }

  // moderation
  categories() {
    return this.get<Category[]>(`${ADMIN}/categories`);
  }
  createCategory(body: Partial<Category>) {
    return this.post<Category>(`${ADMIN}/categories`, body);
  }
  updateCategory(id: number, body: Partial<Category>) {
    return this.patch<Category>(`${ADMIN}/categories/${id}`, body);
  }
  deleteItem(id: number) {
    return this.delete(`${ADMIN}/items/${id}`);
  }
  deleteExpense(id: number) {
    return this.delete(`${ADMIN}/expenses/${id}`);
  }
  deleteReceipt(id: number) {
    return this.delete(`${ADMIN}/expenses/${id}/receipt`);
  }

  // settings, broadcasts, audit
  settings() {
    return this.get<PlatformSettings>(`${ADMIN}/settings`);
  }
  updateSettings(body: Partial<PlatformSettings>) {
    return this.patch<PlatformSettings>(`${ADMIN}/settings`, body);
  }
  broadcast(body: { title: string; body: string; segment: 'all' | 'admins' }) {
    return this.post<{ queued: number }>(`${ADMIN}/broadcasts`, body);
  }
  audit(query: { target_type?: string | null; limit: number; offset: number }) {
    return this.get<ListResponse<AuditEntry>>(`${ADMIN}/audit`, query);
  }

  // app design (backend-driven UI)
  uiMeta() {
    return this.get<UiMeta>(`${ADMIN}/ui/meta`);
  }
  uiVersions() {
    return this.get<UiVersion[]>(`${ADMIN}/ui/versions`);
  }
  createUiDraft(body: UiBody, note: string | null) {
    return this.post<UiVersion>(`${ADMIN}/ui/versions`, { body, note });
  }
  updateUiDraft(id: number, body: UiBody, note: string | null) {
    return this.put<UiVersion>(`${ADMIN}/ui/versions/${id}`, { body, note });
  }
  deleteUiDraft(id: number) {
    return this.delete(`${ADMIN}/ui/versions/${id}`);
  }
  publishUiVersion(id: number) {
    return this.post<UiVersion>(`${ADMIN}/ui/versions/${id}/publish`);
  }
  uploadUiImage(file: File) {
    const form = new FormData();
    form.append('file', file);
    return this.post<{ key: string; url: string }>(`${ADMIN}/ui/images`, form);
  }
  uiStats(days: number) {
    return this.get<UiStat[]>(`${ADMIN}/ui/stats`, { days });
  }
}
