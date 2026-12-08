import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { AdminCircle, AdminCircleMember } from '../../core/models';
import { ROLE_LABELS, Toasts, formatDate } from '../../core/ui';

@Component({
  selector: 'app-circles',
  imports: [FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Круги</h1>
          <p class="muted">{{ total() }} найдено</p>
        </div>
        <input class="input search" type="search" placeholder="Название или ID" aria-label="Поиск кругов" [(ngModel)]="query" (ngModelChange)="search()" />
      </div>

      <div class="chips" role="group" aria-label="Фильтр">
        <button type="button" [class.on]="archived() === null" (click)="setArchived(null)">Все</button>
        <button type="button" [class.on]="archived() === false" (click)="setArchived(false)">Активные</button>
        <button type="button" [class.on]="archived() === true" (click)="setArchived(true)">В архиве</button>
      </div>

      <div class="row">
        <section class="card wide">
          <div class="table-wrap">
            <table class="table">
              <thead><tr><th>Круг</th><th>Валюта</th><th>Участники</th><th>Создан</th><th>Статус</th></tr></thead>
              <tbody>
                @for (c of circles(); track c.id) {
                  <tr class="clickable" [class.selected]="c.id === selected()?.id" (click)="open(c)" (keydown.enter)="open(c)" tabindex="0">
                    <td><b>{{ c.name }}</b><div class="muted small">ID {{ c.id }} · владелец #{{ c.owner_id }}</div></td>
                    <td>{{ c.currency }}</td>
                    <td><b>{{ c.members_count }}</b></td>
                    <td class="muted">{{ date(c.created_at) }}</td>
                    <td><span class="pill" [class.ok]="!c.is_archived" [class.neutral]="c.is_archived">{{ c.is_archived ? 'Архив' : 'Активен' }}</span></td>
                  </tr>
                } @empty {
                  <tr><td colspan="5" class="empty">{{ loading() ? 'Загрузка…' : 'Кругов не найдено' }}</td></tr>
                }
              </tbody>
            </table>
          </div>
          <div class="pager">
            <span class="muted">{{ offset() + 1 }}–{{ offset() + circles().length }} из {{ total() }}</span>
            <button class="btn small" type="button" [disabled]="offset() === 0" (click)="page(-1)">Назад</button>
            <button class="btn small" type="button" [disabled]="offset() + limit >= total()" (click)="page(1)">Дальше</button>
          </div>
        </section>

        <aside class="card narrow detail" aria-label="Карточка круга">
          @if (selected(); as c) {
            <div>
              <h2>{{ c.name }}</h2>
              <div class="muted small">ID {{ c.id }} · {{ c.currency }} · создан {{ date(c.created_at) }}</div>
            </div>
            <h3>Участники</h3>
            @for (m of members(); track m.user_id) {
              <div class="member">
                <span class="avatar">{{ (m.user?.name ?? '?').charAt(0).toUpperCase() }}</span>
                <span class="member-name">
                  <b>{{ m.user?.name ?? 'Пользователь #' + m.user_id }}</b>
                  <span class="muted small">{{ role(m.role) }}{{ m.can_view_reports && m.role !== 'owner' ? ' · отчёты' : '' }}{{ m.blocked_until ? ' · заблокирован' : '' }}</span>
                </span>
                @if (m.role !== 'owner') {
                  <button class="btn ghost small" type="button" (click)="transfer(c, m)">Сделать владельцем</button>
                }
              </div>
            } @empty {
              <p class="muted">Нет участников</p>
            }
            <p class="muted small">Передайте права владельца, если создатель круга потерял доступ к аккаунту.</p>
            <div class="actions">
              <button class="btn" type="button" (click)="toggleArchive(c)">{{ c.is_archived ? 'Вернуть из архива' : 'В архив' }}</button>
              <button class="btn danger" type="button" (click)="remove(c)">Удалить круг</button>
            </div>
          } @else {
            <p class="empty">Выберите круг в списке</p>
          }
        </aside>
      </div>
    </div>
  `,
  styles: `
    .search { width: 320px; max-width: 100%; }
    .small { font-size: 12.5px; }
    .detail { display: flex; flex-direction: column; gap: 12px; align-self: flex-start; }
    h3 { margin: 0; font-size: 12.5px; font-weight: 800; color: var(--muted); text-transform: uppercase; letter-spacing: 0.07em; }
    .member { display: flex; align-items: center; gap: 10px; padding: 8px 0; border-top: 1px solid var(--line); }
    .member-name { flex: 1; display: flex; flex-direction: column; min-width: 0; }
    .actions { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  `,
})
export class CirclesPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);
  private timer: ReturnType<typeof setTimeout> | undefined;

  readonly limit = 50;
  query = '';
  readonly archived = signal<boolean | null>(null);
  readonly offset = signal(0);
  readonly circles = signal<AdminCircle[]>([]);
  readonly total = signal(0);
  readonly loading = signal(false);
  readonly selected = signal<AdminCircle | null>(null);
  readonly members = signal<AdminCircleMember[]>([]);

  constructor() {
    void this.load();
  }

  search(): void {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.offset.set(0);
      void this.load();
    }, 300);
  }

  setArchived(value: boolean | null): void {
    this.archived.set(value);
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
      const r = await this.api.circles({ q: this.query.trim(), archived: this.archived(), limit: this.limit, offset: this.offset() });
      this.circles.set(r.items);
      this.total.set(r.total);
      const current = this.selected();
      if (current) this.selected.set(r.items.find((c) => c.id === current.id) ?? current);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.loading.set(false);
    }
  }

  async open(circle: AdminCircle): Promise<void> {
    this.selected.set(circle);
    this.members.set([]);
    try {
      this.members.set(await this.api.circleMembers(circle.id));
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async transfer(circle: AdminCircle, member: AdminCircleMember): Promise<void> {
    const name = member.user?.name ?? `#${member.user_id}`;
    if (!confirm(`Сделать ${name} владельцем круга «${circle.name}»? Прежний владелец станет администратором.`)) return;
    try {
      await this.api.transferOwner(circle.id, member.user_id);
      this.toasts.show('Владелец изменён');
      await this.load();
      await this.open({ ...circle, owner_id: member.user_id });
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async toggleArchive(circle: AdminCircle): Promise<void> {
    try {
      await this.api.setArchived(circle.id, !circle.is_archived);
      this.selected.set({ ...circle, is_archived: !circle.is_archived });
      this.toasts.show(circle.is_archived ? 'Круг возвращён из архива' : 'Круг в архиве');
      await this.load();
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async remove(circle: AdminCircle): Promise<void> {
    const typed = prompt(`Круг «${circle.name}» и все его заявки и расходы будут удалены навсегда. Введите название круга для подтверждения:`);
    if (typed === null) return;
    if (typed.trim() !== circle.name) {
      this.toasts.show('Название не совпадает — круг не удалён', true);
      return;
    }
    try {
      await this.api.deleteCircle(circle.id);
      this.selected.set(null);
      this.toasts.show('Круг удалён');
      await this.load();
    } catch (e) {
      this.toasts.error(e);
    }
  }

  role(r: string): string {
    return ROLE_LABELS[r] ?? r;
  }

  date = formatDate;
}
