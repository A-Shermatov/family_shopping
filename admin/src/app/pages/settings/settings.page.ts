import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { PlatformSettings } from '../../core/models';
import { Toasts } from '../../core/ui';

/** Platform-wide limits and feature flags. */
@Component({
  selector: 'app-settings',
  imports: [FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Лимиты и функции</h1>
          <p class="muted">Действуют сразу для всех кругов и пользователей.</p>
        </div>
      </div>

      @if (loaded()) {
        <form class="card form" (ngSubmit)="save()">
          <h2>Лимиты</h2>
          <label class="field">
            Максимум участников в круге
            <input class="input" type="number" min="2" max="500" name="members" [(ngModel)]="form.max_circle_members" required />
          </label>
          <label class="field">
            Максимум кругов на одного пользователя
            <input class="input" type="number" min="1" max="100" name="circles" [(ngModel)]="form.max_circles_per_user" required />
          </label>

          <h2>Функции</h2>
          <label class="toggle">
            <input type="checkbox" name="receipts" [(ngModel)]="form.receipts_enabled" />
            <span><b>Загрузка фото чеков</b><small class="muted">Выключите, если заканчивается место на сервере</small></span>
          </label>
          <label class="toggle">
            <input type="checkbox" name="export" [(ngModel)]="form.export_enabled" />
            <span><b>Экспорт отчётов в CSV</b><small class="muted">Кнопка «CSV» в отчётах круга</small></span>
          </label>

          <div><button class="btn primary" type="submit" [disabled]="busy()">Сохранить</button></div>
        </form>
      } @else {
        <p class="muted">Загрузка…</p>
      }
    </div>
  `,
  styles: `
    .form { display: flex; flex-direction: column; gap: 16px; max-width: 560px; }
    .toggle { display: flex; gap: 12px; align-items: flex-start; cursor: pointer; }
    .toggle input { width: 20px; height: 20px; margin-top: 2px; accent-color: var(--acc); }
    .toggle span { display: flex; flex-direction: column; gap: 2px; }
  `,
})
export class SettingsPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  form: PlatformSettings = { max_circle_members: 30, max_circles_per_user: 10, receipts_enabled: true, export_enabled: true };
  readonly loaded = signal(false);
  readonly busy = signal(false);

  constructor() {
    this.api
      .settings()
      .then((s) => {
        this.form = { ...s };
        this.loaded.set(true);
      })
      .catch((e: unknown) => this.toasts.error(e));
  }

  async save(): Promise<void> {
    this.busy.set(true);
    try {
      this.form = { ...(await this.api.updateSettings({
        max_circle_members: Number(this.form.max_circle_members),
        max_circles_per_user: Number(this.form.max_circles_per_user),
        receipts_enabled: this.form.receipts_enabled,
        export_enabled: this.form.export_enabled,
      })) };
      this.toasts.show('Сохранено и записано в журнал аудита');
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }
}
