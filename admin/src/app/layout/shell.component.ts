import { Component, inject } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';

import { AuthService } from '../core/auth.service';
import { ThemeChoice, ThemeService } from '../core/ui';

interface NavItem {
  path: string;
  label: string;
  icon: string;
}

@Component({
  selector: 'app-shell',
  imports: [RouterOutlet, RouterLink, RouterLinkActive],
  template: `
    <div class="layout">
      <aside class="side">
        <div class="brand">
          <span class="logo" aria-hidden="true">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
              <path d="M6 3h12v18l-2-1.5-2 1.5-2-1.5-2 1.5-2-1.5L6 21V3zM9.5 8h5M9.5 12h3.5" />
            </svg>
          </span>
          <span class="brand-text"><b>Харид</b><small>Админ-панель</small></span>
        </div>

        <nav aria-label="Разделы админки">
          @for (item of nav; track item.path) {
            <a [routerLink]="item.path" routerLinkActive="active" class="nav-link">
              <svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <path [attr.d]="item.icon" />
              </svg>
              {{ item.label }}
            </a>
          }
        </nav>

        <div class="side-foot">
          <div class="segmented theme" role="radiogroup" aria-label="Тема">
            @for (t of themes; track t.value) {
              <button type="button" role="radio" [attr.aria-checked]="theme.choice() === t.value" [class.on]="theme.choice() === t.value" (click)="setTheme(t.value)">
                {{ t.label }}
              </button>
            }
          </div>
          <div class="me">
            <span class="avatar">{{ initial() }}</span>
            <span class="me-text"><b>{{ auth.me()?.name }}</b><small>platform_admin</small></span>
            <button type="button" class="btn ghost small" (click)="auth.logout()">Выйти</button>
          </div>
        </div>
      </aside>
      <main class="content">
        <router-outlet />
      </main>
    </div>
  `,
  styles: `
    .layout { display: flex; flex-wrap: wrap; min-height: 100vh; }
    .side {
      flex: 1 1 240px; max-width: 100%; background: var(--card); border-right: 1px solid var(--line);
      padding: 24px 16px; display: flex; flex-direction: column; gap: 24px;
    }
    .content { flex: 999 1 560px; min-width: 0; }
    .brand { display: flex; align-items: center; gap: 10px; padding: 0 8px; }
    .logo { width: 38px; height: 38px; border-radius: 12px; background: var(--acc); color: var(--acc-fg); display: grid; place-items: center; }
    .brand-text, .me-text { display: flex; flex-direction: column; line-height: 1.25; }
    .brand-text small, .me-text small { color: var(--muted); font-weight: 600; font-size: 12px; }
    nav { display: flex; flex-direction: column; gap: 2px; }
    .nav-link {
      display: flex; align-items: center; gap: 12px; height: 42px; padding: 0 12px; border-radius: 12px;
      text-decoration: none; color: var(--text); font-weight: 600;
    }
    .nav-link:hover { background: var(--sunk); }
    .nav-link.active { background: var(--acc-soft); color: var(--acc-ink); font-weight: 800; }
    .side-foot { margin-top: auto; display: flex; flex-direction: column; gap: 10px; }
    .theme { display: flex; }
    .theme button { flex: 1; padding: 0 6px; font-size: 12.5px; }
    .me { display: flex; align-items: center; gap: 10px; padding: 12px; border-radius: 14px; background: var(--sunk); }
    .me-text { flex: 1; min-width: 0; }
  `,
})
export class ShellComponent {
  readonly auth = inject(AuthService);
  readonly theme = inject(ThemeService);

  readonly themes: { value: ThemeChoice; label: string }[] = [
    { value: 'system', label: 'Авто' },
    { value: 'light', label: 'Светлая' },
    { value: 'dark', label: 'Тёмная' },
  ];

  readonly nav: NavItem[] = [
    { path: 'dashboard', label: 'Дашборд', icon: 'M4 4h7v7H4zM13 4h7v4h-7zM13 10h7v10h-7zM4 13h7v7H4z' },
    {
      path: 'users',
      label: 'Пользователи',
      icon: 'M9 11.5a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5M16 4.5a3.5 3.5 0 0 1 0 7M18 14.8c1.8.7 3 2.4 3.5 5.2',
    },
    { path: 'circles', label: 'Круги', icon: 'M12 12m-8 0a8 8 0 1 0 16 0 8 8 0 1 0-16 0M12 12m-3 0a3 3 0 1 0 6 0 3 3 0 1 0-6 0' },
    { path: 'categories', label: 'Категории', icon: 'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z' },
    { path: 'settings', label: 'Лимиты и функции', icon: 'M4 7h10M18 7h2M4 17h4M12 17h8M16 5v4M10 15v4' },
    { path: 'design', label: 'Дизайн', icon: 'M12 3a9 9 0 1 0 0 18c1 0 1.5-.7 1.5-1.5 0-1.2-1-1.5-1-2.5S13.4 15 14.5 15H17a4 4 0 0 0 4-4c0-4.4-4-8-9-8zM7.5 11.5h.01M10 7.5h.01M15 7.5h.01' },
    { path: 'broadcasts', label: 'Рассылки', icon: 'M4 10v4h3l6 4V6L7 10H4zM17 9a4 4 0 0 1 0 6' },
    { path: 'audit', label: 'Журнал аудита', icon: 'M7 4h10v16H7zM10 8h4M10 12h4M10 16h2' },
  ];

  initial(): string {
    return (this.auth.me()?.name ?? '?').charAt(0).toUpperCase();
  }

  setTheme(choice: ThemeChoice): void {
    this.theme.set(choice);
  }
}
