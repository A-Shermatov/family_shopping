import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';
import { AdminUser, AdminUserDetail } from '../../core/models';
import { ROLE_LABELS, Toasts, formatDate, formatDateTime, formatPhone } from '../../core/ui';

type Status = 'active' | 'blocked' | 'admins' | null;

@Component({
  selector: 'app-users',
  imports: [FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Пользователи</h1>
          <p class="muted">{{ total() }} найдено</p>
        </div>
        <input class="input search" type="search" placeholder="ID, имя, email или телефон" aria-label="Поиск пользователей" [(ngModel)]="query" (ngModelChange)="search()" />
      </div>

      <div class="chips" role="group" aria-label="Фильтр">
        @for (f of filters; track f.label) {
          <button type="button" [class.on]="status() === f.value" (click)="setStatus(f.value)">{{ f.label }}</button>
        }
      </div>

      <div class="row">
        <section class="card wide list">
          <div class="table-wrap">
            <table class="table">
              <thead>
                <tr><th>Пользователь</th><th>Телефон</th><th>Круги</th><th>Последний вход</th><th>Статус</th></tr>
              </thead>
              <tbody>
                @for (u of users(); track u.id) {
                  <tr class="clickable" [class.selected]="u.id === selected()?.id" (click)="open(u.id)" (keydown.enter)="open(u.id)" tabindex="0">
                    <td>
                      <div class="person">
                        <span class="avatar">{{ u.name.charAt(0).toUpperCase() }}</span>
                        <span><b>{{ u.name }}</b><div class="sub">{{ u.email ?? 'ID ' + u.id }}</div></span>
                      </div>
                    </td>
                    <td class="muted nowrap">{{ phone(u.phone) }}</td>
                    <td><b>{{ u.circles_count }}</b></td>
                    <td class="muted nowrap">{{ when(u.last_seen_at) }}</td>
                    <td><span class="pill" [class]="pillClass(u)">{{ statusLabel(u) }}</span></td>
                  </tr>
                } @empty {
                  <tr><td colspan="5" class="empty">{{ loading() ? 'Загрузка…' : 'Никого не нашли' }}</td></tr>
                }
              </tbody>
            </table>
          </div>
          <div class="pager">
            <span class="muted">{{ offset() + 1 }}–{{ offset() + users().length }} из {{ total() }}</span>
            <button class="btn small" type="button" [disabled]="offset() === 0" (click)="page(-1)">Назад</button>
            <button class="btn small" type="button" [disabled]="offset() + limit >= total()" (click)="page(1)">Дальше</button>
          </div>
        </section>

        <aside class="card narrow detail" aria-label="Карточка пользователя">
          @if (selected(); as u) {
            <div class="person big">
              <span class="avatar">{{ u.name.charAt(0).toUpperCase() }}</span>
              <span><h2>{{ u.name }}</h2><div class="sub">ID {{ u.id }} · с {{ date(u.created_at) }}</div></span>
            </div>
            <span class="pill" [class]="pillClass(u)">{{ statusLabel(u) }}</span>
            @if (u.is_blocked && u.blocked_reason) {
              <p class="muted">Причина: {{ u.blocked_reason }}</p>
            }
            <dl>
              <dt>Телефон</dt><dd>{{ phone(u.phone) }}</dd>
              <dt>Email</dt><dd>{{ u.email ?? '—' }}</dd>
              <dt>Пол</dt><dd>{{ u.gender === 'male' ? 'Мужской' : u.gender === 'female' ? 'Женский' : 'Не указан' }}</dd>
              <dt>Был в сети</dt><dd>{{ when(u.last_seen_at) }}</dd>
            </dl>
            <h3>Круги</h3>
            @for (c of u.circles; track c.circle_id) {
              <div class="circle-row">
                <span>{{ c.name }}@if (c.is_archived) { <span class="muted"> · архив</span> }</span>
                <b [class.owner]="c.role === 'owner'">{{ role(c.role) }}</b>
              </div>
            } @empty {
              <p class="muted">Не состоит в кругах</p>
            }
            @if (tempPassword(); as pwd) {
              <div class="temp" role="status">
                <span>Временный пароль — сообщите пользователю. Больше он показан не будет.</span>
                <div class="temp-row">
                  <code>{{ pwd }}</code>
                  <button class="btn small" type="button" (click)="copy(pwd)">Копировать</button>
                </div>
              </div>
            }
            <div class="actions">
              <button class="btn small full" type="button" (click)="act('temporary')">Выдать временный пароль</button>
              <button class="btn small" type="button" (click)="act('sessions')">Сбросить сессии</button>
              <button class="btn small" type="button" (click)="act('password')">Заблокировать пароль</button>
              @if (u.id !== myId()) {
                <button class="btn small full" type="button" (click)="act('admin')">
                  {{ u.is_platform_admin ? 'Снять права администратора' : 'Выдать права администратора' }}
                </button>
                @if (u.is_blocked) {
                  <button class="btn primary full" type="button" (click)="act('unblock')">Разблокировать аккаунт</button>
                } @else {
                  <button class="btn danger full" type="button" (click)="act('block')">Заблокировать аккаунт</button>
                }
              }
            </div>
            <p class="muted note">Каждое действие записывается в журнал аудита с вашим IP.</p>
          } @else {
            <p class="empty">Выберите пользователя в списке</p>
          }
        </aside>
      </div>
    </div>
  `,
  styles: `
    .search { width: 320px; max-width: 100%; }
    .nowrap { white-space: nowrap; }
    .detail { display: flex; flex-direction: column; gap: 14px; align-self: flex-start; }
    .detail .pill { align-self: flex-start; }
    .person.big .avatar { width: 56px; height: 56px; font-size: 22px; }
    .person h2 { margin: 0; }
    dl { margin: 0; display: grid; grid-template-columns: auto 1fr; gap: 8px 16px; }
    dt { color: var(--muted); font-weight: 600; }
    dd { margin: 0; font-weight: 700; word-break: break-word; }
    h3 { margin: 0; font-size: 12.5px; font-weight: 800; color: var(--muted); text-transform: uppercase; letter-spacing: 0.07em; }
    .circle-row { display: flex; justify-content: space-between; gap: 10px; padding: 10px 12px; border-radius: 12px; background: var(--sunk); }
    .circle-row b { font-size: 12px; color: var(--muted); }
    .circle-row b.owner { color: var(--acc-ink); }
    .actions { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
    .actions .full { grid-column: 1 / -1; }
    .note { margin: 0; font-size: 12px; }
    .temp { display: flex; flex-direction: column; gap: 8px; padding: 12px; border-radius: 14px; background: var(--warn); color: var(--warn-ink); font-weight: 600; font-size: 13px; }
    .temp-row { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
    .temp code { font-size: 20px; font-weight: 800; letter-spacing: 0.08em; color: var(--text); }
  `,
})
export class UsersPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);
  private readonly auth = inject(AuthService);
  private timer: ReturnType<typeof setTimeout> | undefined;

  readonly limit = 50;
  query = '';
  readonly status = signal<Status>(null);
  readonly offset = signal(0);
  readonly users = signal<AdminUser[]>([]);
  readonly total = signal(0);
  readonly loading = signal(false);
  readonly selected = signal<AdminUserDetail | null>(null);
  readonly tempPassword = signal<string | null>(null);

  readonly filters: { label: string; value: Status }[] = [
    { label: 'Все', value: null },
    { label: 'Активные', value: 'active' },
    { label: 'Заблокированные', value: 'blocked' },
    { label: 'Администраторы', value: 'admins' },
  ];

  constructor() {
    void this.load();
  }

  myId(): number | undefined {
    return this.auth.me()?.id;
  }

  search(): void {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.offset.set(0);
      void this.load();
    }, 300);
  }

  setStatus(value: Status): void {
    this.status.set(value);
    this.offset.set(0);
    void this.load();
  }

  page(direction: number): void {
    this.offset.update((o) => Math.max(0, o + direction * this.limit));
    void this.load();
  }

  async load(): Promise<void> {
    this.loading.set(true);
    try {
      const r = await this.api.users({ q: this.query.trim(), status: this.status(), limit: this.limit, offset: this.offset() });
      this.users.set(r.items);
      this.total.set(r.total);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.loading.set(false);
    }
  }

  async open(id: number): Promise<void> {
    if (this.selected()?.id !== id) this.tempPassword.set(null);
    try {
      this.selected.set(await this.api.user(id));
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async act(action: 'temporary' | 'sessions' | 'password' | 'admin' | 'block' | 'unblock'): Promise<void> {
    const u = this.selected();
    if (!u) return;
    try {
      switch (action) {
        case 'temporary': {
          if (!confirm(`Выдать ${u.name} временный пароль? Текущий пароль перестанет работать, все сессии завершатся.`)) return;
          const r = await this.api.temporaryPassword(u.id);
          this.tempPassword.set(r.password);
          break;
        }
        case 'sessions':
          if (!confirm(`Завершить все сессии ${u.name}?`)) return;
          await this.api.resetSessions(u.id);
          this.toasts.show('Все сессии завершены');
          break;
        case 'password':
          if (!confirm(`Заблокировать пароль ${u.name}? Войти можно будет только с временным паролем от администратора.`)) return;
          await this.api.resetPassword(u.id);
          this.toasts.show('Пароль заблокирован, сессии завершены');
          break;
        case 'admin':
          if (!confirm(u.is_platform_admin ? `Снять права администратора с ${u.name}?` : `Выдать ${u.name} права администратора платформы?`)) return;
          await this.api.setPlatformAdmin(u.id, !u.is_platform_admin);
          this.toasts.show('Права изменены');
          break;
        case 'block': {
          const reason = prompt(`Причина блокировки ${u.name} (необязательно):`);
          if (reason === null) return;
          await this.api.blockUser(u.id, reason.trim() || null);
          this.toasts.show('Аккаунт заблокирован, сессии завершены');
          break;
        }
        case 'unblock':
          await this.api.unblockUser(u.id);
          this.toasts.show('Аккаунт разблокирован');
          break;
      }
      await Promise.all([this.open(u.id), this.load()]);
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async copy(text: string): Promise<void> {
    try {
      await navigator.clipboard.writeText(text);
      this.toasts.show('Скопировано');
    } catch {
      this.toasts.show('Не удалось скопировать — выделите пароль вручную', true);
    }
  }

  statusLabel(u: AdminUser): string {
    if (u.is_blocked) return 'Заблокирован';
    return u.is_platform_admin ? 'Администратор' : 'Активен';
  }

  pillClass(u: AdminUser): string {
    return 'pill ' + (u.is_blocked ? 'bad' : u.is_platform_admin ? 'admin' : 'ok');
  }

  role(r: string): string {
    return ROLE_LABELS[r] ?? r;
  }

  phone = formatPhone;
  when = formatDateTime;
  date = formatDate;
}
