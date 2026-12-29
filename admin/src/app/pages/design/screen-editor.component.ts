import { Component, input } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { ThemeRadius, UiAction, UiBlock, UiFab, UiGradient, UiMeta, UiScreen } from '../../core/models';
import { GradientFieldComponent, ImageFieldComponent, gradientCss, gradientText } from './color-tools';

export const BLOCK_LABELS: Record<string, string> = {
  circle_header: 'Шапка: переключатель круга и месяц',
  month_spending: 'Сумма за месяц и бюджет',
  balance_card: 'Остаток',
  quick_buttons: 'Быстрые кнопки расходов',
  feed: 'Лента расходов и приходов',
  banner: 'Баннер',
  text: 'Текст',
  spacer: 'Отступ',
};

const ROUTE_LABELS: Record<string, string> = {
  '/list': 'Вкладка «Обзор» / «Список»',
  '/my': 'Вкладка «Мой список» (в кругах)',
  '/reports': 'Вкладка «Отчёты»',
  '/circle': 'Вкладка «Ещё» / «Круг»',
  '/settings': 'Настройки',
};

const SHEET_LABELS: Record<string, string> = {
  income: 'Шторка «Приход»',
  quick_expense: 'Шторка «Расход»',
};

const TONE_LABELS: Record<string, string> = {
  accent: 'Акцент',
  warn: 'Предупреждение',
  carry: 'Фиолетовый',
  danger: 'Важное',
  neutral: 'Как карточка',
};

export const ICON_LABELS: Record<string, string> = {
  info: 'ℹ Инфо',
  gift: '🎁 Подарок',
  star: '★ Звезда',
  chart: '📊 График',
  wallet: '👛 Кошелёк',
  savings: '🐷 Копилка',
  celebration: '🎉 Праздник',
  warning: '⚠ Внимание',
  income: '↙ Приход',
  add: '+ Плюс',
  list: '☰ Список',
  settings: '⚙ Настройки',
  home: '⌂ Дом',
  group: '👥 Люди',
  bag: '🛍 Сумка',
  more: '⋯ Ещё',
  link: '↗ Ссылка',
};

/** "navigate:/reports" ↔ {type: 'navigate', route: '/reports'} for one <select>. */
function actionKey(a: UiAction | null | undefined): string {
  if (!a) return '';
  if (a.type === 'open_url') return 'open_url';
  return a.type === 'navigate' ? `navigate:${a.route}` : `sheet:${a.name}`;
}

function actionFrom(key: string): UiAction | null {
  if (key === 'open_url') return { type: 'open_url', url: 'https://' };
  const [type, value] = key.split(':');
  if (type === 'navigate') return { type, route: value };
  if (type === 'sheet') return { type, name: value };
  return null;
}

const ROLE_LABELS: [string, string][] = [
  ['owner', 'владельцам'],
  ['admin', 'админам круга'],
  ['member', 'участникам'],
];

const KIND_LABELS: [string, string][] = [
  ['personal', 'в «Моё»'],
  ['family', 'в общих кругах'],
];

/** The «Обзор» screen of «Моё» as a list of blocks, with a rough preview. */
@Component({
  selector: 'app-screen-editor',
  imports: [FormsModule, GradientFieldComponent, ImageFieldComponent],
  template: `
    <div class="row">
      <div class="card wide">
        <h2>{{ title() }}</h2>
        <p class="muted small">{{ hint() }}</p>

        <ol class="blocks">
          @for (b of screen().blocks; track $index; let i = $index; let last = $last) {
            <li class="block">
              <div class="bhead">
                <b>{{ blockLabel(b.type) }}</b>
                <div class="bbtns">
                  <button type="button" class="btn small ghost" [disabled]="i === 0" (click)="move(i, -1)" aria-label="Выше">↑</button>
                  <button type="button" class="btn small ghost" [disabled]="last" (click)="move(i, 1)" aria-label="Ниже">↓</button>
                  <button type="button" class="btn small danger" (click)="remove(i)">Убрать</button>
                </div>
              </div>

              <div class="fields">
                <label class="field">
                  id
                  <input class="input" [(ngModel)]="b.id" [name]="'id' + i" pattern="[a-z0-9_\\-]{1,32}" maxlength="32" />
                </label>

                @switch (b.type) {
                  @case ('month_spending') {
                    <label class="check"><input type="checkbox" [ngModel]="prop(b, 'show_budget', true)" (ngModelChange)="setProp(b, 'show_budget', $event)" [name]="'sb' + i" /> Полоса бюджета</label>
                    <label class="check"><input type="checkbox" [ngModel]="prop(b, 'show_chips', true)" (ngModelChange)="setProp(b, 'show_chips', $event)" [name]="'sc' + i" /> Плашки «Личное», «Моё в семье»</label>
                  }
                  @case ('feed') {
                    <label class="field">
                      Сколько записей подгружать за раз
                      <input class="input" type="number" min="1" max="60" [ngModel]="prop(b, 'limit', 30)" (ngModelChange)="setProp(b, 'limit', toInt($event, 1, 60))" [name]="'lim' + i" />
                    </label>
                  }
                  @case ('banner') {
                    <label class="field wide-field">
                      Заголовок
                      <input class="input" maxlength="120" [ngModel]="prop(b, 'title', '')" (ngModelChange)="setProp(b, 'title', $event)" [name]="'bt' + i" />
                    </label>
                    <label class="field wide-field">
                      Текст
                      <textarea class="input" rows="2" maxlength="300" [ngModel]="prop(b, 'text', '')" (ngModelChange)="setProp(b, 'text', $event || null)" [name]="'bx' + i"></textarea>
                    </label>
                    <label class="field">
                      Цвет
                      <select class="input" [ngModel]="prop(b, 'tone', 'accent')" (ngModelChange)="setProp(b, 'tone', $event)" [name]="'tone' + i">
                        @for (t of meta().tones; track t) {
                          <option [value]="t">{{ toneLabel(t) }}</option>
                        }
                      </select>
                    </label>
                    <div class="field wide-field">
                      Картинка (необязательно)
                      <app-image-field [value]="prop(b, 'image', null)" (changed)="setProp(b, 'image', $event)" />
                    </div>
                    <div class="field wide-field">
                      <app-gradient-field label="Свой фон градиентом (вместо цвета)" [value]="prop(b, 'gradient', null)" [start]="tone(prop(b, 'tone', 'accent')).bg" (changed)="setProp(b, 'gradient', $event)" />
                    </div>
                    <label class="field">
                      Иконка
                      <select class="input" [ngModel]="prop(b, 'icon', '')" (ngModelChange)="setProp(b, 'icon', $event || null)" [name]="'ic' + i">
                        <option value="">Без иконки</option>
                        @for (ic of meta().icons; track ic) {
                          <option [value]="ic">{{ iconLabel(ic) }}</option>
                        }
                      </select>
                    </label>
                    <label class="field">
                      По нажатию
                      <select class="input" [ngModel]="actionKey(b.action)" (ngModelChange)="setBlockAction(b, $event)" [name]="'ac' + i">
                        <option value="">Ничего</option>
                        @for (k of actionKeys(); track k) {
                          <option [value]="k">{{ actionLabel(k) }}</option>
                        }
                      </select>
                    </label>
                    @if (b.action?.type === 'open_url') {
                      <label class="field wide-field">
                        Ссылка (https, домен из списка разрешённых)
                        <input class="input" type="url" maxlength="500" [ngModel]="urlOf(b)" (ngModelChange)="setUrl(b, $event)" [name]="'url' + i" />
                      </label>
                    }
                    <label class="field">
                      Подпись кнопки
                      <input class="input" maxlength="120" placeholder="Без неё нажимается весь баннер" [ngModel]="prop(b, 'button', '')" (ngModelChange)="setProp(b, 'button', $event || null)" [name]="'bb' + i" />
                    </label>
                    <label class="check"><input type="checkbox" [ngModel]="prop(b, 'dismissible', true)" (ngModelChange)="setProp(b, 'dismissible', $event)" [name]="'dm' + i" /> Можно скрыть крестиком</label>
                  }
                  @case ('text') {
                    <label class="field wide-field">
                      Текст
                      <textarea class="input" rows="2" maxlength="300" [ngModel]="prop(b, 'text', '')" (ngModelChange)="setProp(b, 'text', $event)" [name]="'tx' + i"></textarea>
                    </label>
                    <label class="field">
                      Вид
                      <select class="input" [ngModel]="prop(b, 'style', 'body')" (ngModelChange)="setProp(b, 'style', $event)" [name]="'ts' + i">
                        <option value="title">Заголовок</option>
                        <option value="body">Обычный</option>
                        <option value="muted">Серый, мелкий</option>
                      </select>
                    </label>
                  }
                  @case ('spacer') {
                    <label class="field">
                      Высота, px
                      <input class="input" type="number" min="0" max="64" [ngModel]="prop(b, 'height', 12)" (ngModelChange)="setProp(b, 'height', toInt($event, 0, 64))" [name]="'h' + i" />
                    </label>
                  }
                }

                <div class="field wide-field">
                  Кому показывать
                  <div class="conds">
                    @for (r of roleLabels; track r[0]) {
                      <label class="check"><input type="checkbox" [ngModel]="hasCond(b, 'roles', r[0])" (ngModelChange)="toggleCond(b, 'roles', r[0], $event)" [name]="'r' + r[0] + i" /> {{ r[1] }}</label>
                    }
                    @for (k of kindLabels; track k[0]) {
                      <label class="check"><input type="checkbox" [ngModel]="hasCond(b, 'circle_kinds', k[0])" (ngModelChange)="toggleCond(b, 'circle_kinds', k[0], $event)" [name]="'k' + k[0] + i" /> {{ k[1] }}</label>
                    }
                  </div>
                  <small class="muted">Ничего не отмечено — всем.</small>
                </div>
                <label class="field">
                  Только новым, дней после регистрации
                  <input class="input" type="number" min="1" max="365" placeholder="всем" [ngModel]="b.show?.new_users_days ?? ''" (ngModelChange)="setNewUsers(b, $event)" [name]="'nu' + i" />
                </label>
                <label class="field">
                  Показывать с
                  <input class="input" type="date" [ngModel]="b.show?.from ?? ''" (ngModelChange)="setShow(b, 'from', $event)" [name]="'from' + i" />
                </label>
                <label class="field">
                  по
                  <input class="input" type="date" [ngModel]="b.show?.to ?? ''" (ngModelChange)="setShow(b, 'to', $event)" [name]="'to' + i" />
                </label>
              </div>
            </li>
          }
        </ol>

        <div class="add">
          <select class="input" [(ngModel)]="newType" name="newType">
            @for (t of types(); track t) {
              <option [value]="t">{{ blockLabel(t) }}</option>
            }
          </select>
          <button type="button" class="btn" [disabled]="screen().blocks.length >= 30" (click)="add()">Добавить блок</button>
        </div>

        @if (withFab()) {
        <h3>Плавающие кнопки внизу</h3>
        <p class="muted small">До трёх. Основная кнопка залита акцентным цветом.</p>
        @for (f of screen().fab; track $index; let i = $index) {
          <div class="fab">
            <label class="field">
              Подпись
              <input class="input" maxlength="24" [(ngModel)]="f.label" [name]="'fl' + i" />
            </label>
            <label class="field">
              Иконка
              <select class="input" [ngModel]="f.icon ?? ''" (ngModelChange)="f.icon = $event || null" [name]="'fi' + i">
                <option value="">Плюс</option>
                @for (ic of meta().icons; track ic) {
                  <option [value]="ic">{{ iconLabel(ic) }}</option>
                }
              </select>
            </label>
            <label class="field">
              Вид
              <select class="input" [(ngModel)]="f.style" [name]="'fs' + i">
                <option value="primary">Основная</option>
                <option value="secondary">Второстепенная</option>
              </select>
            </label>
            <label class="field">
              Открывает
              <select class="input" [ngModel]="actionKey(f.action)" (ngModelChange)="setFabAction(f, $event)" [name]="'fa' + i">
                @for (k of actionKeys(); track k) {
                  <option [value]="k">{{ actionLabel(k) }}</option>
                }
              </select>
            </label>
            <button type="button" class="btn small danger" (click)="screen().fab.splice(i, 1)">Убрать</button>
          </div>
        }
        <button type="button" class="btn" [disabled]="screen().fab.length >= 3" (click)="addFab()">Добавить кнопку</button>
        }
      </div>

      <div class="narrow">
        <div class="card">
          <h2>Предпросмотр</h2>
          <p class="muted small">Схематично: цифры и записи в приложении настоящие. Блоки вне своих дат показаны бледно.</p>
          <div class="phone" [style.background]="c('bg')" [style.color]="c('text')">
            @for (b of screen().blocks; track $index) {
              <div [style.opacity]="inDates(b) ? 1 : 0.35">
                @switch (b.type) {
                  @case ('circle_header') {
                    <div class="p-head"><span class="p-pill" [style.background]="c('card')">Моё ▾</span><span [style.color]="c('muted')">Декабрь</span></div>
                  }
                  @case ('month_spending') {
                    <div class="p-hero" [style.background]="c('hero')" [style.color]="c('heroFg')" [style.border-radius.px]="radius().card + 4">
                      <small [style.color]="c('heroMuted')">Потрачено в этом месяце</small>
                      <b>1 240 сом.</b>
                      @if (prop(b, 'show_budget', true)) {
                        <div class="p-bar" [style.background]="c('heroChip')"><i [style.background]="c('heroFg')"></i></div>
                      }
                      @if (prop(b, 'show_chips', true)) {
                        <span class="p-chip" [style.background]="c('heroChip')">Личное · 940</span>
                      }
                    </div>
                  }
                  @case ('balance_card') {
                    <div class="p-card" [style.background]="c('card')" [style.border-radius.px]="radius().card"><small [style.color]="c('muted')">Остаток</small><b>3 760 сом.</b></div>
                  }
                  @case ('quick_buttons') {
                    <div class="p-quick">
                      @for (q of ['Такси', 'Обед', 'Проезд']; track q) {
                        <span [style.background]="c('card')" [style.border-radius.px]="radius().field">{{ q }}</span>
                      }
                    </div>
                  }
                  @case ('feed') {
                    <small class="p-label" [style.color]="c('muted')">Сегодня · 80 сом.</small>
                    <div class="p-card" [style.background]="c('card')" [style.border-radius.px]="radius().card">
                      <div class="p-line"><span>Обед</span><b>−45</b></div>
                      <div class="p-line"><span>Такси</span><b>−35</b></div>
                      <small [style.color]="c('muted')">Вкладки «Расходы / Приходы», по {{ prop(b, 'limit', 30) }} записей, дальше при прокрутке</small>
                    </div>
                  }
                  @case ('banner') {
                    <div class="p-banner" [style.background]="bannerBg(b)" [style.color]="bannerFg(b)" [style.border-radius.px]="radius().card">
                      @if (prop(b, 'image', null); as img) {
                        <img class="p-img" [src]="imageUrl(img)" alt="" />
                      }
                      <div>
                        <b>{{ prop(b, 'title', '') || 'Заголовок баннера' }}</b>
                        @if (prop(b, 'text', '')) {
                          <small>{{ prop(b, 'text', '') }}</small>
                        }
                        @if (prop(b, 'button', '') && b.action) {
                          <u>{{ prop(b, 'button', '') }}</u>
                        }
                      </div>
                      @if (prop(b, 'dismissible', true)) {
                        <span>✕</span>
                      }
                    </div>
                  }
                  @case ('text') {
                    <div [class]="'p-text ' + prop(b, 'style', 'body')" [style.color]="prop(b, 'style', 'body') === 'muted' ? c('muted') : null">{{ prop(b, 'text', '') || 'Текст' }}</div>
                  }
                  @case ('spacer') {
                    <div [style.height.px]="prop(b, 'height', 12)"></div>
                  }
                }
              </div>
            }
            @if (screen().fab.length) {
              <div class="p-fabs">
                @for (f of screen().fab; track $index) {
                  <span
                    [style.background]="f.style === 'secondary' ? c('card') : c('acc')"
                    [style.color]="f.style === 'secondary' ? c('accInk') : c('accFg')"
                    >{{ f.label || 'Кнопка' }}</span
                  >
                }
              </div>
            }
          </div>
        </div>
      </div>
    </div>
  `,
  styles: `
    h2 { margin: 0 0 6px; font-size: 18px; }
    h3 { margin: 22px 0 4px; font-size: 15px; }
    .small { font-size: 12.5px; }
    .blocks { list-style: none; margin: 14px 0; padding: 0; display: flex; flex-direction: column; gap: 10px; }
    .block { border: 1px solid var(--line); border-radius: 14px; padding: 10px 12px; }
    .bhead { display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .bbtns { display: flex; gap: 4px; }
    .fields { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 10px; margin-top: 8px; align-items: end; }
    .wide-field { grid-column: 1 / -1; }
    .check { display: flex; gap: 8px; align-items: center; font-weight: 600; font-size: 13.5px; }
    .check input { width: 18px; height: 18px; accent-color: var(--acc); }
    .conds { display: flex; flex-wrap: wrap; gap: 6px 16px; }
    .add { display: flex; gap: 10px; flex-wrap: wrap; }
    .add select { flex: 1 1 240px; }
    .fab { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 10px; align-items: end; margin: 10px 0; padding: 10px 12px; border: 1px solid var(--line); border-radius: 14px; }
    .phone { border-radius: 28px; padding: 14px 12px; display: flex; flex-direction: column; gap: 10px; border: 6px solid #1b1f1d; max-width: 320px; font-size: 13px; }
    .p-head { display: flex; justify-content: space-between; align-items: center; font-weight: 800; }
    .p-pill { padding: 5px 12px; border-radius: 99px; }
    .p-hero { padding: 12px; display: flex; flex-direction: column; gap: 4px; }
    .p-hero b { font-size: 20px; }
    .p-bar { height: 7px; border-radius: 99px; overflow: hidden; }
    .p-bar i { display: block; width: 62%; height: 100%; }
    .p-chip { align-self: flex-start; padding: 2px 8px; border-radius: 99px; font-size: 11px; font-weight: 700; }
    .p-card { padding: 10px 12px; display: flex; flex-direction: column; gap: 3px; }
    .p-card b { font-size: 17px; }
    .p-line { display: flex; justify-content: space-between; font-weight: 700; }
    .p-line b { font-size: 13px; }
    .p-label { font-weight: 800; margin: 0 4px -4px; }
    .p-quick { display: flex; gap: 6px; }
    .p-quick span { flex: 1; text-align: center; padding: 10px 4px; font-weight: 700; }
    .p-banner { padding: 10px 12px; display: flex; flex-wrap: wrap; justify-content: space-between; gap: 8px; }
    .p-img { width: 100%; max-height: 90px; object-fit: cover; border-radius: 10px; }
    .p-banner div { display: flex; flex-direction: column; gap: 2px; }
    .p-text.title { font-size: 18px; font-weight: 800; }
    .p-text.body { font-weight: 600; }
    .p-text.muted { font-size: 12px; font-weight: 600; }
    .p-fabs { display: flex; gap: 8px; justify-content: flex-end; margin-top: 4px; }
    .p-fabs span { padding: 10px 14px; border-radius: 16px; font-weight: 800; }
  `,
})
export class ScreenEditorComponent {
  readonly screen = input.required<UiScreen>();
  readonly meta = input.required<UiMeta>();
  readonly radius = input.required<ThemeRadius>();
  /** CSS colour of a theme token in the current preview mode. */
  readonly color = input.required<(token: string) => string>();
  readonly title = input('Блоки экрана');
  readonly hint = input('Сверху вниз, как в приложении. Данные внутри блоков приложение берёт само.');
  /** Block types this screen may hold (null: any). */
  readonly allowedTypes = input<string[] | null>(null);
  readonly withFab = input(true);
  /** «Приход» / «Расход» sheets open only from «Обзор» in «Моё». */
  readonly allowSheets = input(true);

  readonly roleLabels = ROLE_LABELS;
  readonly kindLabels = KIND_LABELS;

  newType = 'banner';
  readonly actionKey = actionKey;
  readonly actionFrom = actionFrom;

  c(token: string): string {
    return this.color()(token);
  }

  tone(t: string): { bg: string; fg: string } {
    switch (t) {
      case 'warn':
        return { bg: this.c('warn'), fg: this.c('warnInk') };
      case 'carry':
        return { bg: this.c('carry'), fg: this.c('carryInk') };
      case 'danger':
        return { bg: this.c('dangerSoft'), fg: this.c('danger') };
      case 'neutral':
        return { bg: this.c('card'), fg: this.c('text') };
      default:
        return { bg: this.c('accSoft'), fg: this.c('accInk') };
    }
  }

  imageUrl(key: string): string {
    return `/api/v1/ui/images/${key}`;
  }

  bannerBg(b: UiBlock): string {
    const g = this.prop(b, 'gradient', null) as UiGradient | null;
    return g ? gradientCss(g) : this.tone(this.prop(b, 'tone', 'accent')).bg;
  }

  bannerFg(b: UiBlock): string {
    const g = this.prop(b, 'gradient', null) as UiGradient | null;
    return g ? gradientText(g) : this.tone(this.prop(b, 'tone', 'accent')).fg;
  }

  blockLabel(t: string): string {
    return BLOCK_LABELS[t] ?? t;
  }
  toneLabel(t: string): string {
    return TONE_LABELS[t] ?? t;
  }
  iconLabel(t: string): string {
    return ICON_LABELS[t] ?? t;
  }

  types(): string[] {
    const allowed = this.allowedTypes();
    return allowed ? this.meta().block_types.filter((t) => allowed.includes(t)) : this.meta().block_types;
  }

  actionKeys(): string[] {
    const m = this.meta();
    const sheets = this.allowSheets() ? m.sheets.map((s) => `sheet:${s}`) : [];
    return [...sheets, ...m.routes.map((r) => `navigate:${r}`), 'open_url'];
  }

  actionLabel(key: string): string {
    if (key === 'open_url') return 'Ссылка на сайт';
    const [type, value] = key.split(':');
    return (type === 'sheet' ? SHEET_LABELS[value] : ROUTE_LABELS[value]) ?? value;
  }

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  prop(b: UiBlock, key: string, fallback: any): any {
    const v = b.props?.[key];
    return v === undefined || v === null ? fallback : v;
  }

  setProp(b: UiBlock, key: string, value: unknown): void {
    b.props = { ...(b.props ?? {}) };
    if (value === null || value === undefined || value === '') delete b.props[key];
    else b.props[key] = value;
  }

  setShow(b: UiBlock, key: 'from' | 'to', value: string): void {
    const show = { ...(b.show ?? {}) };
    show[key] = value || null;
    this.cleanShow(b, show);
  }

  inDates(b: UiBlock): boolean {
    const today = new Date().toISOString().slice(0, 10);
    if (b.show?.from && today < b.show.from) return false;
    if (b.show?.to && today > b.show.to) return false;
    return true;
  }

  toInt(v: unknown, min: number, max: number): number {
    return Math.max(min, Math.min(max, Math.round(Number(v) || 0)));
  }

  move(i: number, delta: number): void {
    const blocks = this.screen().blocks;
    const [b] = blocks.splice(i, 1);
    blocks.splice(i + delta, 0, b);
  }

  remove(i: number): void {
    this.screen().blocks.splice(i, 1);
  }

  add(): void {
    if (!this.types().includes(this.newType)) this.newType = this.types()[0];
    const blocks = this.screen().blocks;
    let n = 1;
    while (blocks.some((b) => b.id === `${this.newType.replace('_', '-')}-${n}`)) n++;
    const block: UiBlock = { id: `${this.newType.replace('_', '-')}-${n}`, type: this.newType };
    if (this.newType === 'banner') block.props = { title: 'Новый баннер', tone: 'accent' };
    if (this.newType === 'text') block.props = { text: 'Текст', style: 'body' };
    blocks.push(block);
  }

  setFabAction(f: UiFab, key: string): void {
    if (key === actionKey(f.action)) return;
    const a = actionFrom(key);
    if (a) f.action = a;
  }

  setBlockAction(b: UiBlock, key: string): void {
    if (key === actionKey(b.action)) return; // keep the typed link
    b.action = actionFrom(key);
  }

  urlOf(b: UiBlock): string {
    return b.action?.type === 'open_url' ? b.action.url : '';
  }

  setUrl(b: UiBlock, url: string): void {
    b.action = { type: 'open_url', url: url.trim() };
  }

  hasCond(b: UiBlock, key: 'roles' | 'circle_kinds', value: string): boolean {
    return b.show?.[key]?.includes(value) ?? false;
  }

  toggleCond(b: UiBlock, key: 'roles' | 'circle_kinds', value: string, on: boolean): void {
    const show = { ...(b.show ?? {}) };
    const list = new Set(show[key] ?? []);
    if (on) list.add(value);
    else list.delete(value);
    show[key] = list.size ? [...list] : null;
    this.cleanShow(b, show);
  }

  setNewUsers(b: UiBlock, value: unknown): void {
    const show = { ...(b.show ?? {}) };
    const n = Math.round(Number(value));
    show.new_users_days = value === '' || value === null || !n ? null : Math.max(1, Math.min(365, n));
    this.cleanShow(b, show);
  }

  private cleanShow(b: UiBlock, show: NonNullable<UiBlock['show']>): void {
    for (const k of Object.keys(show) as (keyof typeof show)[]) {
      if (show[k] === null || show[k] === undefined || show[k] === '') delete show[k];
    }
    b.show = Object.keys(show).length ? show : null;
  }

  addFab(): void {
    this.screen().fab.push({ label: 'Кнопка', icon: 'add', style: 'primary', action: { type: 'sheet', name: 'quick_expense' } });
  }
}
