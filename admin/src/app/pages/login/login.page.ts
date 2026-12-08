import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';

import { errorMessage } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';

@Component({
  selector: 'app-login',
  imports: [FormsModule],
  template: `
    <div class="wrap">
      <form class="card box" (ngSubmit)="submit()">
        <span class="logo" aria-hidden="true">
          <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M5.5 8h13l-1 12h-11l-1-12zM9 8a3 3 0 0 1 6 0" />
          </svg>
        </span>
        <h1>Админ-панель</h1>
        <p class="muted">Вход для администраторов платформы — тот же номер и пароль, что в приложении.</p>

        <label class="field">
          Номер телефона
          <input class="input" name="phone" type="tel" autocomplete="tel" placeholder="+992 90 123 45 67" [(ngModel)]="phone" required />
        </label>
        <label class="field">
          Пароль
          <input class="input" name="password" type="password" autocomplete="current-password" [(ngModel)]="password" required />
        </label>

        @if (error()) {
          <div class="error-box" role="alert">{{ error() }}</div>
        }

        <button class="btn primary" type="submit" [disabled]="busy()">{{ busy() ? 'Входим…' : 'Войти' }}</button>
      </form>
    </div>
  `,
  styles: `
    .wrap { min-height: 100vh; display: grid; place-items: center; padding: 24px; }
    .box { width: 100%; max-width: 420px; display: flex; flex-direction: column; gap: 14px; padding: 32px; }
    .box p { margin: 0 0 6px; }
    .logo { width: 52px; height: 52px; border-radius: 16px; background: var(--acc); color: var(--acc-fg); display: grid; place-items: center; }
    .btn { height: 50px; margin-top: 4px; }
  `,
})
export class LoginPage {
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);

  phone = '';
  password = '';
  readonly busy = signal(false);
  readonly error = signal<string | null>(null);

  async submit(): Promise<void> {
    this.error.set(null);
    this.busy.set(true);
    try {
      const raw = this.phone.trim();
      await this.auth.login(raw.startsWith('+') ? raw : `+992${raw}`, this.password);
      await this.router.navigateByUrl('/dashboard');
    } catch (err) {
      this.error.set(errorMessage(err));
    } finally {
      this.busy.set(false);
    }
  }
}
