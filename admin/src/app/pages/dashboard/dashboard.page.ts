import { Component, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';

import { AdminApi } from '../../core/api.service';
import { AuditEntry, PlatformStats } from '../../core/models';
import { ACTION_LABELS, Toasts, formatDateTime, formatMoney } from '../../core/ui';

interface Bar {
  label: string;
  count: number;
  height: number;
}

@Component({
  selector: 'app-dashboard',
  imports: [RouterLink],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Дашборд</h1>
          <p class="muted">Платформа за последние {{ days() }} дн.</p>
        </div>
        <div class="segmented" role="tablist" aria-label="Период">
          @for (d of periods; track d) {
            <button type="button" role="tab" [attr.aria-selected]="days() === d" [class.on]="days() === d" (click)="setDays(d)">{{ d }} дней</button>
          }
        </div>
      </div>

      @if (stats(); as s) {
        <div class="kpis">
          <section class="card kpi">
            <span class="kpi-label">Пользователи</span>
            <span class="kpi-value">{{ n(s.users_total) }}</span>
            <span class="kpi-delta">+{{ n(s.users_new) }} за период · {{ n(s.users_blocked) }} заблок.</span>
          </section>
          <section class="card kpi">
            <span class="kpi-label">Активные круги</span>
            <span class="kpi-value">{{ n(s.circles_active) }}</span>
            <span class="kpi-delta">+{{ n(s.circles_new) }} за период</span>
          </section>
          <section class="card kpi">
            <span class="kpi-label">Заявок создано</span>
            <span class="kpi-value">{{ n(s.items_created) }}</span>
            <span class="kpi-delta">за период</span>
          </section>
          <section class="card kpi">
            <span class="kpi-label">Куплено позиций</span>
            <span class="kpi-value">{{ n(s.items_purchased) }}</span>
            <span class="kpi-delta">{{ n(s.expenses_count) }} расходов проведено</span>
          </section>
        </div>

        <div class="row">
          <section class="card wide chart-card">
            <div class="chart-head">
              <div>
                <h2>Регистрации и активность</h2>
                <p class="muted">Новые пользователи по дням</p>
              </div>
              <div class="mini-stats">
                <div><small>DAU</small><b>{{ n(s.dau) }}</b></div>
                <div><small>MAU</small><b>{{ n(s.mau) }}</b></div>
                <div><small>DAU / MAU</small><b>{{ s.mau ? ((s.dau / s.mau) * 100).toFixed(0) : 0 }}%</b></div>
              </div>
            </div>
            <div class="chart" role="img" [attr.aria-label]="'Регистрации по дням за ' + days() + ' дней'">
              @for (bar of bars(); track bar.label; let last = $last) {
                <span class="bar" [class.last]="last" [style.height.%]="bar.height" [title]="bar.label + ': ' + bar.count"></span>
              }
            </div>
            <div class="axis muted">
              <span>{{ bars()[0]?.label }}</span>
              <span>{{ bars()[bars().length - 1]?.label }}</span>
            </div>
          </section>

          <section class="card narrow">
            <h2>Объём расходов</h2>
            <p class="muted">Проведённые расходы по валютам</p>
            @for (c of s.expenses_by_currency; track c.currency) {
              <div class="money-row">
                <div class="money-head"><b>{{ c.currency }}</b><b>{{ money(c.total) }}</b></div>
                <div class="track"><div class="fill" [style.width.%]="share(c.total)"></div></div>
                <small class="muted">{{ c.count }} расх. · {{ c.circles }} кругов</small>
              </div>
            } @empty {
              <p class="empty">Расходов пока нет</p>
            }
          </section>
        </div>
      } @else if (error()) {
        <div class="error-box">{{ error() }}</div>
      } @else {
        <p class="muted">Загрузка…</p>
      }

      <section class="card">
        <div class="chart-head">
          <h2>Последние действия администраторов</h2>
          <a routerLink="/audit">Весь журнал</a>
        </div>
        <div class="table-wrap">
          <table class="table">
            <thead><tr><th>Когда</th><th>Действие</th><th>Объект</th><th>IP</th></tr></thead>
            <tbody>
              @for (a of audit(); track a.id) {
                <tr>
                  <td class="muted">{{ when(a.created_at) }}</td>
                  <td><b>{{ actionLabel(a.action) }}</b></td>
                  <td>{{ a.target_type }}{{ a.target_id ? ' #' + a.target_id : '' }}</td>
                  <td class="muted">{{ a.ip_address ?? '—' }}</td>
                </tr>
              } @empty {
                <tr><td colspan="4" class="empty">Действий пока не было</td></tr>
              }
            </tbody>
          </table>
        </div>
      </section>
    </div>
  `,
  styles: `
    .kpi { display: flex; flex-direction: column; gap: 8px; }
    .kpi-label { color: var(--muted); font-weight: 700; }
    .kpi-value { font-size: 30px; font-weight: 800; letter-spacing: -0.02em; }
    .kpi-delta { color: var(--acc-ink); font-weight: 700; font-size: 12.5px; }
    .chart-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-start; gap: 12px; margin-bottom: 14px; }
    .chart-head p { margin: 2px 0 0; }
    .mini-stats { display: flex; gap: 20px; }
    .mini-stats div { display: flex; flex-direction: column; }
    .mini-stats small { color: var(--muted); font-weight: 700; font-size: 12px; }
    .mini-stats b { font-size: 18px; }
    .chart { height: 200px; display: flex; align-items: flex-end; gap: 4px; border-bottom: 1px solid var(--line); }
    .bar { flex: 1; min-height: 2px; background: var(--bar); border-radius: 5px 5px 2px 2px; }
    .bar.last { background: var(--acc); }
    .axis { display: flex; justify-content: space-between; font-size: 12px; margin-top: 8px; }
    .money-row { display: flex; flex-direction: column; gap: 6px; margin-top: 14px; }
    .money-head { display: flex; justify-content: space-between; }
    .track { height: 8px; border-radius: 4px; background: var(--sunk); }
    .fill { height: 8px; border-radius: 4px; background: var(--acc); }
  `,
})
export class DashboardPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  readonly periods = [7, 30, 90];
  readonly days = signal(30);
  readonly stats = signal<PlatformStats | null>(null);
  readonly audit = signal<AuditEntry[]>([]);
  readonly error = signal<string | null>(null);

  readonly bars = computed<Bar[]>(() => {
    const s = this.stats();
    if (!s) return [];
    const counts = new Map(s.registrations.map((r) => [r.day.slice(0, 10), r.count]));
    const result: { label: string; count: number }[] = [];
    const today = new Date();
    for (let i = s.period_days - 1; i >= 0; i--) {
      const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - i);
      const key = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
      result.push({ label: d.toLocaleDateString('ru-RU', { day: 'numeric', month: 'short' }), count: counts.get(key) ?? 0 });
    }
    const max = Math.max(1, ...result.map((r) => r.count));
    return result.map((r) => ({ ...r, height: (r.count / max) * 100 }));
  });

  constructor() {
    void this.load();
    this.api
      .audit({ limit: 6, offset: 0 })
      .then((r) => this.audit.set(r.items))
      .catch((e: unknown) => this.toasts.error(e));
  }

  setDays(d: number): void {
    this.days.set(d);
    void this.load();
  }

  private async load(): Promise<void> {
    this.error.set(null);
    try {
      this.stats.set(await this.api.stats(this.days()));
    } catch (e) {
      this.error.set('Не удалось загрузить статистику');
      this.toasts.error(e);
    }
  }

  share(total: string): number {
    const all = this.stats()?.expenses_by_currency ?? [];
    const max = Math.max(1, ...all.map((c) => Number(c.total)));
    return (Number(total) / max) * 100;
  }

  n(value: number): string {
    return value.toLocaleString('ru-RU');
  }

  money = formatMoney;
  when = formatDateTime;
  actionLabel(action: string): string {
    return ACTION_LABELS[action] ?? action;
  }
}
