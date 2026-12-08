import { JsonPipe } from '@angular/common';
import { Component, inject, signal } from '@angular/core';

import { AdminApi } from '../../core/api.service';
import { AuditEntry } from '../../core/models';
import { ACTION_LABELS, Toasts, formatDateTime } from '../../core/ui';

/** Append-only history of every super-admin action. */
@Component({
  selector: 'app-audit',
  imports: [JsonPipe],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Журнал аудита</h1>
          <p class="muted">Кто, когда и что изменил. Записи нельзя изменить или удалить — это гарантирует база данных.</p>
        </div>
      </div>

      <div class="chips" role="group" aria-label="Тип объекта">
        @for (f of filters; track f.label) {
          <button type="button" [class.on]="target() === f.value" (click)="setTarget(f.value)">{{ f.label }}</button>
        }
      </div>

      <section class="card">
        <div class="table-wrap">
          <table class="table">
            <thead><tr><th>Когда</th><th>Администратор</th><th>Действие</th><th>Объект</th><th>Детали</th><th>IP</th></tr></thead>
            <tbody>
              @for (a of entries(); track a.id) {
                <tr>
                  <td class="muted nowrap">{{ when(a.created_at) }}</td>
                  <td>#{{ a.admin_user_id }}</td>
                  <td><span class="pill" [class]="pillClass(a.action)">{{ label(a.action) }}</span></td>
                  <td class="nowrap">{{ a.target_type }}{{ a.target_id ? ' #' + a.target_id : '' }}</td>
                  <td><code>{{ a.payload ? (a.payload | json) : '—' }}</code></td>
                  <td class="muted">{{ a.ip_address ?? '—' }}</td>
                </tr>
              } @empty {
                <tr><td colspan="6" class="empty">{{ loading() ? 'Загрузка…' : 'Записей нет' }}</td></tr>
              }
            </tbody>
          </table>
        </div>
        <div class="pager">
          <span class="muted">{{ total() }} записей</span>
          <button class="btn small" type="button" [disabled]="offset() === 0" (click)="page(-1)">Новее</button>
          <button class="btn small" type="button" [disabled]="offset() + limit >= total()" (click)="page(1)">Старее</button>
        </div>
      </section>
    </div>
  `,
  styles: `
    .nowrap { white-space: nowrap; }
    code { font-size: 12px; color: var(--muted); white-space: pre-wrap; word-break: break-word; }
  `,
})
export class AuditPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  readonly limit = 50;
  readonly target = signal<string | null>(null);
  readonly offset = signal(0);
  readonly entries = signal<AuditEntry[]>([]);
  readonly total = signal(0);
  readonly loading = signal(false);

  readonly filters: { label: string; value: string | null }[] = [
    { label: 'Все', value: null },
    { label: 'Пользователи', value: 'user' },
    { label: 'Круги', value: 'circle' },
    { label: 'Категории', value: 'category' },
    { label: 'Расходы', value: 'expense' },
    { label: 'Заявки', value: 'item' },
    { label: 'Настройки', value: 'settings' },
    { label: 'Рассылки', value: 'broadcast' },
  ];

  constructor() {
    void this.load();
  }

  setTarget(value: string | null): void {
    this.target.set(value);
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
      const r = await this.api.audit({ target_type: this.target(), limit: this.limit, offset: this.offset() });
      this.entries.set(r.items);
      this.total.set(r.total);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.loading.set(false);
    }
  }

  label(action: string): string {
    return ACTION_LABELS[action] ?? action;
  }

  pillClass(action: string): string {
    if (action.endsWith('.block') || action.endsWith('.delete')) return 'pill bad';
    if (action.startsWith('settings') || action.startsWith('broadcast')) return 'pill warn';
    if (action.startsWith('user')) return 'pill admin';
    return 'pill neutral';
  }

  when = formatDateTime;
}
