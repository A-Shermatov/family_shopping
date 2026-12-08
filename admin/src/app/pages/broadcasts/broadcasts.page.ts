import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { Toasts } from '../../core/ui';

/** Service push notifications to all users or to administrators only. */
@Component({
  selector: 'app-broadcasts',
  imports: [FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Рассылки</h1>
          <p class="muted">Сервисное push-уведомление. Получат пользователи с установленным приложением.</p>
        </div>
      </div>

      <div class="row">
        <form class="card wide form" (ngSubmit)="send()">
          <label class="field">
            Заголовок
            <input class="input" name="title" maxlength="200" [(ngModel)]="title" required />
          </label>
          <label class="field">
            Текст
            <textarea class="input" name="body" rows="4" maxlength="500" [(ngModel)]="body" required></textarea>
          </label>
          <div class="field">
            Кому
            <div class="chips" role="radiogroup" aria-label="Кому">
              <button type="button" role="radio" [attr.aria-checked]="segment === 'all'" [class.on]="segment === 'all'" (click)="segment = 'all'">Всем пользователям</button>
              <button type="button" role="radio" [attr.aria-checked]="segment === 'admins'" [class.on]="segment === 'admins'" (click)="segment = 'admins'">Только администраторам</button>
            </div>
          </div>
          <div><button class="btn primary" type="submit" [disabled]="busy() || !title.trim() || !body.trim()">Отправить</button></div>
          @if (result() !== null) {
            <p class="muted">Поставлено в очередь: {{ result() }} получателей. Доставку выполняет воркер уведомлений.</p>
          }
        </form>

        <aside class="card narrow preview" aria-label="Предпросмотр">
          <h2>Так увидят на телефоне</h2>
          <div class="phone-note">
            <span class="app-icon" aria-hidden="true"></span>
            <div>
              <b>{{ title || 'Заголовок' }}</b>
              <p>{{ body || 'Текст уведомления' }}</p>
            </div>
          </div>
        </aside>
      </div>
    </div>
  `,
  styles: `
    .form { display: flex; flex-direction: column; gap: 16px; }
    .form p { margin: 0; }
    .preview { align-self: flex-start; display: flex; flex-direction: column; gap: 14px; }
    .phone-note { display: flex; gap: 12px; padding: 14px; border-radius: 18px; background: var(--sunk); }
    .phone-note p { margin: 4px 0 0; color: var(--muted); white-space: pre-line; word-break: break-word; }
    .app-icon { width: 36px; height: 36px; border-radius: 10px; background: var(--acc); flex: none; }
  `,
})
export class BroadcastsPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  title = '';
  body = '';
  segment: 'all' | 'admins' = 'all';
  readonly busy = signal(false);
  readonly result = signal<number | null>(null);

  async send(): Promise<void> {
    const who = this.segment === 'all' ? 'всем пользователям' : 'администраторам';
    if (!confirm(`Отправить уведомление ${who}? Отменить отправку будет нельзя.`)) return;
    this.busy.set(true);
    try {
      const r = await this.api.broadcast({ title: this.title.trim(), body: this.body.trim(), segment: this.segment });
      this.result.set(r.queued);
      this.title = '';
      this.body = '';
      this.toasts.show('Рассылка поставлена в очередь');
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }
}
