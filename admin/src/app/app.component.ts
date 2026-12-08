import { Component, inject } from '@angular/core';
import { RouterOutlet } from '@angular/router';

import { ThemeService, Toasts } from './core/ui';

@Component({
  selector: 'app-root',
  imports: [RouterOutlet],
  template: `
    <router-outlet />
    <div class="toasts" aria-live="polite">
      @for (t of toasts.list(); track t.id) {
        <div class="toast" [class.error]="t.error">{{ t.text }}</div>
      }
    </div>
  `,
})
export class AppComponent {
  readonly toasts = inject(Toasts);
  // Applies the saved theme on startup.
  private readonly theme = inject(ThemeService);
}
