import { Component, inject, input, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { API, AdminApi } from '../../core/api.service';
import { UiGradient } from '../../core/models';
import { Toasts } from '../../core/ui';

/** The browser's eyedropper: picks a colour anywhere on the screen (Chrome, Edge, Opera). */
interface EyeDropperResult {
  sRGBHex: string;
}
interface EyeDropperApi {
  open(): Promise<EyeDropperResult>;
}

export const canPickFromScreen = typeof window !== 'undefined' && 'EyeDropper' in window;

/** #RRGGBB in upper case, or null when the person pressed Esc. */
export async function pickFromScreen(): Promise<string | null> {
  if (!canPickFromScreen) return null;
  try {
    const Ctor = (window as unknown as { EyeDropper: new () => EyeDropperApi }).EyeDropper;
    const { sRGBHex } = await new Ctor().open();
    return toHex(sRGBHex);
  } catch {
    return null; // cancelled
  }
}

/** Chrome gives #rrggbb; some versions give rgb(r, g, b). */
function toHex(value: string): string | null {
  if (/^#[0-9a-f]{6}$/i.test(value)) return value.toUpperCase();
  const m = value.match(/(\d+)\D+(\d+)\D+(\d+)/);
  if (!m) return null;
  return '#' + [m[1], m[2], m[3]].map((n) => Number(n).toString(16).padStart(2, '0')).join('').toUpperCase();
}

export function gradientCss(g: UiGradient): string {
  return `linear-gradient(${g.angle ?? 135}deg, ${g.from}, ${g.to})`;
}

/** Text colour that stays readable on a gradient (same rule as the app). */
export function gradientText(g: UiGradient): string {
  const lum = (hex: string) => {
    const ch = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
    const [r, gg, b] = ch.map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
    return 0.2126 * r + 0.7152 * gg + 0.0722 * b;
  };
  return (lum(g.from) + lum(g.to)) / 2 > 0.45 ? '#16201A' : '#FFFFFF';
}

const HEX = /^#[0-9A-Fa-f]{6}$/;

/** A small «pipette» button next to a colour; hidden where the browser can't pick from the screen. */
@Component({
  selector: 'app-pipette',
  template: `
    @if (supported) {
      <button type="button" class="pipette" title="Пипетка: взять цвет с экрана" aria-label="Пипетка" (click)="pick()">
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">
          <path
            fill="currentColor"
            d="M20.7 5.6 18.4 3.3a1 1 0 0 0-1.4 0l-3.1 3.1-1.3-1.3-1.4 1.4 1.4 1.4L4 16.5V20h3.5l8.6-8.6 1.4 1.4 1.4-1.4-1.3-1.3 3.1-3.1a1 1 0 0 0 0-1.4ZM6.7 18H6v-.7l8-8 .7.7-8 8Z"
          />
        </svg>
      </button>
    }
  `,
  styles: `
    .pipette { width: 36px; height: 36px; border: 1px solid var(--line); border-radius: 10px; background: var(--card); color: var(--text); cursor: pointer; display: grid; place-items: center; padding: 0; }
    .pipette:hover { background: var(--sunk); }
  `,
})
export class PipetteComponent {
  readonly supported = canPickFromScreen;
  readonly picked = output<string>();

  async pick(): Promise<void> {
    const hex = await pickFromScreen();
    if (hex) this.picked.emit(hex);
  }
}

/** Off, or two colours and an angle, with a live sample. */
@Component({
  selector: 'app-gradient-field',
  imports: [FormsModule, PipetteComponent],
  template: `
    <label class="switch">
      <input type="checkbox" [checked]="!!value()" (change)="toggle($any($event.target).checked)" />
      {{ label() }}
    </label>
    @if (value(); as g) {
      <div class="grad">
        <div class="sample" [style.background]="css(g)" [style.color]="text(g)">Аа 1 240</div>
        <div class="stops">
          @for (stop of stops; track stop.key) {
            <div class="stop">
              <small class="muted">{{ stop.label }}</small>
              <div class="row">
                <input type="color" [value]="g[stop.key]" (input)="set(stop.key, $any($event.target).value)" [attr.aria-label]="stop.label" />
                <input class="input hex" [class.bad]="!valid(g[stop.key])" [value]="g[stop.key]" (change)="set(stop.key, $any($event.target).value)" [attr.aria-label]="stop.label + ', код'" />
                <app-pipette (picked)="set(stop.key, $event)" />
              </div>
            </div>
          }
          <label class="stop">
            <small class="muted">Направление, {{ g.angle ?? 135 }}°</small>
            <input type="range" min="0" max="359" step="1" [value]="g.angle ?? 135" (input)="setAngle($any($event.target).value)" aria-label="Угол градиента" />
          </label>
        </div>
      </div>
    }
  `,
  styles: `
    .switch { display: flex; gap: 8px; align-items: center; font-weight: 600; font-size: 13.5px; cursor: pointer; }
    .grad { display: grid; grid-template-columns: 110px 1fr; gap: 12px; margin-top: 8px; align-items: start; }
    .sample { height: 96px; border-radius: 14px; display: grid; place-items: center; font-weight: 800; font-size: 18px; border: 1px solid var(--line); }
    .stops { display: flex; flex-direction: column; gap: 8px; }
    .stop { display: flex; flex-direction: column; gap: 4px; }
    .row { display: flex; gap: 8px; align-items: center; }
    .row input[type='color'] { width: 40px; height: 36px; border: 1px solid var(--line); border-radius: 10px; padding: 2px; background: var(--card); cursor: pointer; }
    .hex { width: 110px; height: 36px; font-family: ui-monospace, monospace; font-size: 13px; }
    .hex.bad { border-color: var(--danger-ink); }
    input[type='range'] { width: 100%; }
  `,
})
export class GradientFieldComponent {
  readonly value = input<UiGradient | null | undefined>(null);
  readonly label = input('Градиентом');
  /** First colour when the gradient is switched on. */
  readonly start = input('#0F8A5F');
  readonly changed = output<UiGradient | null>();

  readonly stops = [
    { key: 'from' as const, label: 'Начало' },
    { key: 'to' as const, label: 'Конец' },
  ];

  css = gradientCss;
  text = gradientText;

  valid(v: string): boolean {
    return HEX.test(v);
  }

  toggle(on: boolean): void {
    const from = HEX.test(this.start()) ? this.start().toUpperCase() : '#0F8A5F';
    this.changed.emit(on ? { from, to: '#2B6CB0', angle: 135 } : null);
  }

  set(key: 'from' | 'to', raw: string): void {
    const g = this.value();
    if (!g) return;
    let v = raw.trim();
    if (v && !v.startsWith('#')) v = '#' + v;
    this.changed.emit({ ...g, [key]: v.toUpperCase() });
  }

  setAngle(raw: string): void {
    const g = this.value();
    if (!g) return;
    const angle = Math.max(0, Math.min(359, Math.round(Number(raw) || 0)));
    this.changed.emit({ ...g, angle });
  }
}

/** A picture for a banner or the announcement: uploaded to the server, kept by its key. */
@Component({
  selector: 'app-image-field',
  template: `
    <div class="img">
      @if (value(); as key) {
        <img [src]="url(key)" alt="" />
      }
      <div class="btns">
        <label class="btn small">
          {{ value() ? 'Другая картинка' : 'Добавить картинку' }}
          <input type="file" accept="image/png,image/jpeg,image/webp" hidden (change)="upload($any($event.target))" />
        </label>
        @if (value()) {
          <button type="button" class="btn small ghost" (click)="changed.emit(null)">Убрать</button>
        }
        @if (busy()) {
          <small class="muted">Загружаю…</small>
        }
      </div>
      <small class="muted">PNG, JPEG или WEBP до 1 МБ. Лучше широкая, примерно 3:1.</small>
    </div>
  `,
  styles: `
    .img { display: flex; flex-direction: column; gap: 6px; }
    img { width: 100%; max-width: 360px; max-height: 140px; object-fit: cover; border-radius: 12px; border: 1px solid var(--line); }
    .btns { display: flex; gap: 8px; align-items: center; }
    label.btn { cursor: pointer; }
  `,
})
export class ImageFieldComponent {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);
  readonly value = input<string | null | undefined>(null);
  readonly changed = output<string | null>();
  readonly busy = signal(false);

  url(key: string): string {
    return `${API}/ui/images/${key}`;
  }

  async upload(target: HTMLInputElement): Promise<void> {
    const file = target.files?.[0];
    target.value = '';
    if (!file) return;
    if (file.size > 1024 * 1024) {
      this.toasts.show('Картинка больше 1 МБ: уменьшите её', true);
      return;
    }
    this.busy.set(true);
    try {
      const { key } = await this.api.uploadUiImage(file);
      this.changed.emit(key);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }
}
