import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { ThemeRadius, UiBody, UiContent, UiGradient, UiStat, UiMeta, UiNav, UiNavTab, UiScreen, UiVersion } from '../../core/models';
import { Toasts, formatDateTime } from '../../core/ui';
import { ContentEditorComponent } from './content-editor.component';
import { GradientFieldComponent, PipetteComponent, canPickFromScreen, gradientCss } from './color-tools';
import { ICON_LABELS, ScreenEditorComponent } from './screen-editor.component';

type Mode = 'light' | 'dark';

/** What each colour token of the app is used for. */
const TOKEN_LABELS: Record<string, string> = {
  bg: 'Фон экрана',
  card: 'Карточки',
  sunk: 'Поля ввода и подложки',
  line: 'Линии и рамки',
  text: 'Основной текст',
  muted: 'Второстепенный текст',
  acc: 'Акцент: кнопки, переключатели',
  accFg: 'Текст на акцентной кнопке',
  accSoft: 'Акцент: мягкий фон (выбранная вкладка)',
  accInk: 'Акцент: текст и ссылки',
  warn: 'Предупреждение: фон',
  warnInk: 'Предупреждение: текст',
  warnDot: 'Счётчик на вкладке',
  carry: 'Перенос и «себе»: фон',
  carryInk: 'Перенос и «себе»: текст',
  danger: 'Опасное действие: текст',
  dangerSoft: 'Опасное действие: фон',
  hero: 'Шапка с суммой: фон',
  heroFg: 'Шапка с суммой: текст',
  heroMuted: 'Шапка с суммой: подписи',
  heroChip: 'Шапка с суммой: плашки (с прозрачностью)',
  scrim: 'Затемнение под шторкой (с прозрачностью)',
  shadow: 'Тень (с прозрачностью)',
};

const FONT_LABELS: Record<string, string> = {
  manrope: 'Manrope (сейчас в приложении)',
  inter: 'Inter',
  nunito: 'Nunito',
  rubik: 'Rubik',
  montserrat: 'Montserrat',
  open_sans: 'Open Sans',
  roboto: 'Roboto',
};

const RADIUS_LABELS: { key: keyof ThemeRadius; label: string }[] = [
  { key: 'card', label: 'Карточки' },
  { key: 'field', label: 'Поля ввода' },
  { key: 'button', label: 'Большие кнопки' },
  { key: 'sheet', label: 'Шторки снизу' },
];

const SCREENS = [
  {
    key: 'personal_home',
    label: '«Обзор» в «Моё»',
    title: 'Блоки экрана «Обзор» в «Моё»',
    hint: 'Сверху вниз, как в приложении. Данные внутри блоков приложение берёт само.',
    empty: 'Экран сейчас встроенный: шапка, сумма за месяц, остаток, быстрые кнопки и лента, кнопки «Приход» и «Расход».',
    slot: false,
  },
  {
    key: 'shared_list_top',
    label: 'Баннеры в «Списке»',
    title: 'Баннеры над общим списком',
    hint: 'Показываются в общих кругах над суммой списка. Только баннеры, текст и отступы.',
    empty: 'Над общим списком сейчас ничего нет.',
    slot: true,
  },
  {
    key: 'reports_top',
    label: 'Баннеры в «Отчётах»',
    title: 'Баннеры в «Отчётах»',
    hint: 'В отчётах круга и в личных отчётах «Моё». Чтобы показать только в одном месте, отметьте «в «Моё»» или «в общих кругах».',
    empty: 'В отчётах сейчас ничего нет.',
    slot: true,
  },
];

const TAB_LABELS: Record<string, string> = {
  list: 'Главная (Обзор / Список)',
  my: 'Мой список',
  reports: 'Отчёты',
  circle: 'Ещё / Круг',
};

const HEX = /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/;

function luminance(hex: string): number {
  const ch = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
  const lin = ch.map((c) => (c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)));
  return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2];
}

function contrast(a: string, b: string): number {
  const [l1, l2] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (l1 + 0.05) / (l2 + 0.05);
}

/** #RRGGBBAA → rgba() for the preview. */
function css(hex: string): string {
  if (hex.length !== 9) return hex;
  const n = (i: number) => parseInt(hex.slice(i, i + 2), 16);
  return `rgba(${n(1)}, ${n(3)}, ${n(5)}, ${(n(7) / 255).toFixed(2)})`;
}

const STATUS: Record<UiVersion['status'], { label: string; cls: string }> = {
  published: { label: 'Опубликована', cls: 'ok' },
  draft: { label: 'Черновик', cls: 'admin' },
  archived: { label: 'В истории', cls: 'neutral' },
};

function emptyContent(): UiContent {
  return { texts: {}, notice: null, app_update: null, announcement: null, quick_defaults: [] };
}

/** What is saved: half-filled parts are left out rather than refused. */
function cleanContent(c: UiContent): Partial<UiContent> {
  const out: Partial<UiContent> = {};
  if (Object.keys(c.texts).length) out.texts = c.texts;
  if (c.notice?.text.trim()) out.notice = c.notice;
  if (c.app_update && c.app_update.url.trim()) out.app_update = c.app_update;
  if (c.announcement && (c.announcement.title.trim() || c.announcement.text.trim())) out.announcement = c.announcement;
  const quick = c.quick_defaults.filter((q) => q.title.trim() && String(q.amount).trim());
  if (quick.length) out.quick_defaults = quick.map((q) => ({ ...q, amount: String(q.amount).replace(',', '.') }));
  return out;
}

/** The draft to continue: the most recently saved one, unless the last publication came after it.
 * An older draft is a leftover; opening it would publish an old look on top of the newer one. */
export function workingDraft(versions: UiVersion[], published: UiVersion | undefined): UiVersion | null {
  const time = (iso: string) => Date.parse(iso) || 0;
  const drafts = versions.filter((v) => v.status === 'draft').sort((a, b) => time(b.updated_at) - time(a.updated_at));
  const newest = drafts[0];
  if (!newest) return null;
  if (published?.published_at && time(newest.updated_at) < time(published.published_at)) return null;
  return newest;
}

/** «Sent to 3 open apps»: so it is clear whether phones heard about it at once. */
function publishReach(n: number | null | undefined): string {
  if (!n) return 'Открытых приложений сейчас нет: телефоны получат дизайн, когда приложение откроют.';
  return `Сразу применится в открытых приложениях: ${n}.`;
}

function draftReach(n: number | null | undefined): string {
  if (!n) return 'Ваше приложение сейчас не на связи: черновик подтянется, когда его откроете.';
  return 'На телефоне администратора он появится сразу, если включён «Черновик дизайна» в настройках.';
}

/** The app's theme (colours, font, corner radii), published to every phone. */
@Component({
  selector: 'app-design',
  imports: [FormsModule, ScreenEditorComponent, PipetteComponent, GradientFieldComponent, ContentEditorComponent],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Дизайн приложения</h1>
          <p class="muted">
            Тема (цвета, шрифт, скругления), экраны и нижнее меню. Черновик видите только вы; после публикации
            открытые приложения обновятся сразу, остальные — когда их откроют.
          </p>
        </div>
      </div>

      @if (meta(); as m) {
        <div class="card draftbar">
          <div class="head">
            <h2>
              @if (draftId()) {
                Черновик №{{ draftId() }}
              } @else {
                Новый черновик
              }
            </h2>
            <div class="segmented">
              <button type="button" [class.on]="tab() === 'theme'" (click)="tab.set('theme')">Тема</button>
              <button type="button" [class.on]="tab() === 'screen'" (click)="tab.set('screen')">Экраны</button>
              <button type="button" [class.on]="tab() === 'menu'" (click)="tab.set('menu')">Нижнее меню</button>
              <button type="button" [class.on]="tab() === 'content'" (click)="tab.set('content')">Тексты и прочее</button>
              <button type="button" [class.on]="tab() === 'stats'" (click)="openStats()">Статистика</button>
            </div>
          </div>
          <label class="field">
            Заметка к версии
            <input class="input" maxlength="200" [ngModel]="note()" (ngModelChange)="note.set($event)" name="note" placeholder="Например, новогодняя тема" />
          </label>
          @if (warnings().length) {
            <div class="warnings">
              @for (w of warnings(); track w) {
                <p>{{ w }}</p>
              }
            </div>
          }
          <div class="actions">
            <button type="button" class="btn" [disabled]="busy()" (click)="save()">Сохранить черновик</button>
            <button type="button" class="btn primary" [disabled]="busy()" (click)="saveAndPublish()">Опубликовать</button>
            <button type="button" class="btn ghost" [disabled]="busy()" (click)="startFrom(null)">Начать заново со встроенного вида</button>
          </div>
          <p class="muted small">
            Проверить черновик на своём телефоне: в приложении Настройки → «Черновик дизайна» (видно только администраторам).
          </p>
        </div>

        @if (tab() === 'screen') {
          <div class="screenbar">
            <div class="segmented">
              @for (k of screenKeys; track k.key) {
                <button type="button" [class.on]="screenKey() === k.key" (click)="screenKey.set(k.key)">{{ k.label }}</button>
              }
            </div>
            <div class="segmented">
              <button type="button" [class.on]="mode() === 'light'" (click)="mode.set('light')">Светлая</button>
              <button type="button" [class.on]="mode() === 'dark'" (click)="mode.set('dark')">Тёмная</button>
            </div>
          </div>
          <div class="card domains">
            <label class="field">
              Разрешённые домены для ссылок, через запятую
              <input class="input" [(ngModel)]="linkDomains" name="domains" placeholder="например, jupiter.tj" />
            </label>
            <small class="muted">Баннер или кнопка могут открыть только сайт с этих доменов (и их поддоменов), по https.</small>
          </div>
          @if (screens[screenKey()]; as sc) {
            <div class="screenbar">
              <span></span>
              <button type="button" class="btn ghost" (click)="dropScreen()">{{ screenKey() === 'personal_home' ? 'Вернуть встроенный экран' : 'Убрать баннеры с экрана' }}</button>
            </div>
            <app-screen-editor
              [screen]="sc"
              [meta]="m"
              [radius]="radius()"
              [color]="colorFn"
              [title]="currentScreen().title"
              [hint]="currentScreen().hint"
              [allowedTypes]="currentScreen().slot ? slotTypes : null"
              [withFab]="!currentScreen().slot"
              [allowSheets]="!currentScreen().slot"
            />
          } @else {
            <div class="card">
              <h2>{{ currentScreen().title }}</h2>
              <p class="muted">{{ currentScreen().empty }}</p>
              <button type="button" class="btn primary" (click)="customizeScreen()">{{ currentScreen().slot ? 'Добавить баннеры' : 'Настроить экран' }}</button>
            </div>
          }
        }

        @if (tab() === 'stats') {
          <div class="card">
            <div class="screenbar">
              <h2>Показы и нажатия баннеров</h2>
              <div class="segmented">
                @for (d of [7, 30, 90]; track d) {
                  <button type="button" [class.on]="statsDays() === d" (click)="loadStats(d)">{{ d }} дней</button>
                }
              </div>
            </div>
            <p class="muted small">Показ считается раз в день на телефоне. Черновики на телефонах администраторов не считаются. Нужна сборка приложения с этой версии.</p>
            @if (stats().length) {
              <table class="stats">
                <thead>
                  <tr><th>Где</th><th>Баннер</th><th>Показы</th><th>Нажатия</th><th>Доля нажатий</th></tr>
                </thead>
                <tbody>
                  @for (s of stats(); track s.screen + s.block_id) {
                    <tr>
                      <td>{{ statPlace(s.screen) }}</td>
                      <td>{{ statTitle(s.screen, s.block_id) }}</td>
                      <td>{{ s.views }}</td>
                      <td>{{ s.taps }}</td>
                      <td>{{ s.views ? ((s.taps / s.views) * 100).toFixed(1) + '%' : '—' }}</td>
                    </tr>
                  }
                </tbody>
              </table>
            } @else {
              <p class="muted">Пока ни одного показа за это время.</p>
            }
          </div>
        }

        @if (tab() === 'content') {
          <app-content-editor [content]="content" [meta]="m" />
        }

        @if (tab() === 'menu') {
          <div class="row">
            @for (kind of navKinds; track kind.key) {
              <div class="card narrow">
                <h2>{{ kind.title }}</h2>
                @if (navOf(kind.key); as tabs) {
                  <ol class="tabs-list">
                    @for (t of tabs; track $index; let i = $index; let last = $last) {
                      <li>
                        <select class="input" [(ngModel)]="t.tab" [name]="kind.key + 'tab' + i">
                          @for (opt of tabOptions(kind.key); track opt) {
                            <option [value]="opt">{{ tabLabel(opt) }}</option>
                          }
                        </select>
                        <input class="input" maxlength="16" [(ngModel)]="t.label" [name]="kind.key + 'label' + i" />
                        <select class="input" [ngModel]="t.icon ?? ''" (ngModelChange)="t.icon = $event || null" [name]="kind.key + 'icon' + i">
                          <option value="">Своя иконка вкладки</option>
                          @for (ic of m.icons; track ic) {
                            <option [value]="ic">{{ iconLabel(ic) }}</option>
                          }
                        </select>
                        <div class="vbtns">
                          <button type="button" class="btn small ghost" [disabled]="i === 0" (click)="moveTab(tabs, i, -1)" aria-label="Выше">↑</button>
                          <button type="button" class="btn small ghost" [disabled]="last" (click)="moveTab(tabs, i, 1)" aria-label="Ниже">↓</button>
                          <button type="button" class="btn small danger" [disabled]="t.tab === 'list' || tabs.length <= 2" (click)="tabs.splice(i, 1)">Убрать</button>
                        </div>
                      </li>
                    }
                  </ol>
                  <div class="actions">
                    <button type="button" class="btn" [disabled]="tabs.length >= tabOptions(kind.key).length" (click)="addTab(kind.key)">Добавить вкладку</button>
                    <button type="button" class="btn ghost" (click)="setNav(kind.key, null)">Вернуть встроенное меню</button>
                  </div>
                  <p class="muted small">Главную вкладку убрать нельзя. Подпись до 16 символов.</p>
                } @else {
                  <p class="muted">Сейчас встроенное: {{ defaultLabels(kind.key) }}.</p>
                  <button type="button" class="btn primary" (click)="setNav(kind.key, defaultsOf(kind.key))">Настроить меню</button>
                }
              </div>
            }
          </div>
        }

        <div class="row">
          @if (tab() === 'theme') {
          <div class="card wide editor">
            <div class="head">
              <h2>Тема</h2>
              <div class="segmented">
                <button type="button" [class.on]="mode() === 'light'" (click)="mode.set('light')">Светлая</button>
                <button type="button" [class.on]="mode() === 'dark'" (click)="mode.set('dark')">Тёмная</button>
              </div>
            </div>

            <label class="field">
              Шрифт
              <select class="input" [ngModel]="font()" (ngModelChange)="font.set($event)" name="font">
                @for (f of m.fonts; track f) {
                  <option [value]="f">{{ fontLabel(f) }}</option>
                }
              </select>
            </label>

            <h3>Скругления, px</h3>
            <div class="radii">
              @for (r of radiusLabels; track r.key) {
                <label class="field">
                  {{ r.label }}
                  <input class="input" type="number" min="0" max="40" [ngModel]="radius()[r.key]" (ngModelChange)="setRadius(r.key, $event)" [name]="'r-' + r.key" />
                </label>
              }
            </div>

            <h3>Цвета: {{ mode() === 'light' ? 'светлая тема' : 'тёмная тема' }}</h3>
            <div class="tokens">
              @for (t of m.color_tokens; track t) {
                <div class="token" [class.changed]="isChanged(t)">
                  <input type="color" [value]="value(t).slice(0, 7)" (input)="pickColor(t, $any($event.target).value)" [attr.aria-label]="label(t)" />
                  <div class="token-text">
                    <b>{{ label(t) }}</b>
                    <small class="muted">{{ t }}</small>
                  </div>
                  <input class="input hex" [class.bad]="!valid(value(t))" [value]="value(t)" (change)="typeColor(t, $any($event.target).value)" [attr.aria-label]="label(t) + ', код'" />
                  <app-pipette (picked)="pickColor(t, $event)" />
                  <button type="button" class="btn ghost small" [disabled]="!isChanged(t)" (click)="reset(t)">Сбросить</button>
                </div>
              }
            </div>
            @if (!canPick) {
              <p class="muted small">Пипетка, чтобы взять цвет прямо с экрана, работает в Chrome и Edge на компьютере.</p>
            }

            <h3>Градиент: {{ mode() === 'light' ? 'светлая тема' : 'тёмная тема' }}</h3>
            <p class="muted small">Большие цветные карточки (сумма за месяц, отчёты, список) вместо одного цвета «{{ label('hero') }}». Приложения, обновлённые до этой версии, покажут градиент, остальные останутся с обычным цветом.</p>
            <app-gradient-field label="Большая карточка градиентом" [value]="heroGradient()" [start]="value('hero').slice(0, 7)" (changed)="setGradient('hero', $event)" />

          </div>
          }

          <div class="narrow side">
            @if (tab() === 'theme') {
            <div class="card">
              <h2>Предпросмотр</h2>
              <p class="muted small">Примерно, как в приложении. Шрифт показывается, только если он есть на этом компьютере.</p>
              <div class="phone" [style.background]="c('bg')" [style.color]="c('text')" [style.font-family]="fontFamily()">
                <div class="hero" [style.background]="heroBackground()" [style.color]="c('heroFg')" [style.border-radius.px]="radius().card + 4">
                  <small [style.color]="c('heroMuted')">Потрачено в декабре</small>
                  <b>1 240,00 сом.</b>
                  <span class="chip" [style.background]="c('heroChip')">из 2 000</span>
                </div>
                <div class="pcard" [style.background]="c('card')" [style.border-radius.px]="radius().card">
                  <div class="line1">Молоко <span class="tag" [style.background]="c('warn')" [style.color]="c('warnInk')">срочно</span></div>
                  <small [style.color]="c('muted')">Добавила Мама · 2 шт.</small>
                  <div class="sep" [style.background]="c('sunk')"></div>
                  <div class="line1">Интернет <span class="tag" [style.background]="c('carry')" [style.color]="c('carryInk')">×2</span></div>
                  <small [style.color]="c('accInk')">Взял в работу</small>
                </div>
                <div class="pfield" [style.background]="c('sunk')" [style.color]="c('muted')" [style.border-radius.px]="radius().field">Название товара</div>
                <div class="pbtn" [style.background]="c('acc')" [style.color]="c('accFg')" [style.border-radius.px]="radius().button">Купить выбранное</div>
                <div class="pdanger" [style.background]="c('dangerSoft')" [style.color]="c('danger')" [style.border-radius.px]="radius().field">Удалить</div>
                <div class="tabs" [style.background]="c('card')" [style.box-shadow]="'0 8px 24px ' + c('shadow')">
                  <span class="tab on" [style.background]="c('accSoft')" [style.color]="c('accInk')">Список</span>
                  <span class="tab" [style.color]="c('muted')">Мой список <i [style.background]="c('warnDot')">3</i></span>
                  <span class="tab" [style.color]="c('muted')">Отчёты</span>
                </div>
              </div>
            </div>
            }

            <div class="card">
              <h2>Версии</h2>
              @if (versions().length === 0) {
                <p class="muted">Пока ничего не опубликовано: в приложении встроенная тема.</p>
              }
              <ul class="versions">
                @for (v of versions(); track v.id) {
                  <li>
                    <div>
                      <span class="pill" [class]="'pill ' + status(v).cls">{{ status(v).label }}</span>
                      @if (v.revision) {
                        <b>Ревизия {{ v.revision }}</b>
                      } @else {
                        <b>№{{ v.id }}</b>
                      }
                      <div class="muted small">{{ v.note || 'без заметки' }} · {{ when(v) }}</div>
                    </div>
                    <div class="vbtns">
                      @if (v.status === 'draft') {
                        <button type="button" class="btn small" (click)="edit(v)">Открыть</button>
                        <button type="button" class="btn small danger" (click)="remove(v)">Удалить</button>
                      } @else {
                        <button type="button" class="btn small" (click)="startFrom(v)">Взять за основу</button>
                        @if (v.status === 'archived') {
                          <button type="button" class="btn small" (click)="rollback(v)">Вернуть</button>
                        }
                      }
                    </div>
                  </li>
                }
              </ul>
            </div>
          </div>
        </div>
      } @else {
        <p class="muted">Загрузка…</p>
      }
    </div>
  `,
  styles: `
    h2 { margin: 0 0 12px; font-size: 18px; }
    h3 { margin: 18px 0 10px; font-size: 15px; }
    .small { font-size: 12.5px; }
    .draftbar { margin-bottom: 14px; display: flex; flex-direction: column; gap: 12px; }
    .head { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
    .screenbar { display: flex; justify-content: space-between; gap: 12px; flex-wrap: wrap; margin-bottom: 14px; }
    app-screen-editor { display: block; margin-bottom: 14px; }
    .domains { margin-bottom: 14px; display: flex; flex-direction: column; gap: 6px; }
    .tabs-list { list-style: none; margin: 0 0 12px; padding: 0; display: flex; flex-direction: column; gap: 8px; }
    .tabs-list li { display: grid; grid-template-columns: 1fr 1fr 1fr auto; gap: 6px; align-items: center; }
    .editor .head { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
    .grid2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; }
    .radii { display: grid; grid-template-columns: repeat(auto-fit, minmax(120px, 1fr)); gap: 12px; }
    .tokens { display: flex; flex-direction: column; gap: 6px; }
    .token { display: grid; grid-template-columns: 44px 1fr 130px auto auto; gap: 10px; align-items: center; padding: 6px 8px; border-radius: 12px; }
    .token.changed { background: var(--acc-soft); }
    .token input[type='color'] { width: 40px; height: 36px; border: 1px solid var(--line); border-radius: 10px; padding: 2px; background: var(--card); cursor: pointer; }
    .token-text { display: flex; flex-direction: column; min-width: 0; }
    .token-text b { font-size: 13.5px; }
    .hex { height: 36px; font-family: ui-monospace, monospace; font-size: 13px; }
    .hex.bad { border-color: var(--danger-ink); }
    .warnings { padding: 10px 14px; border-radius: 12px; background: var(--warn); color: var(--warn-ink); font-weight: 600; font-size: 13.5px; }
    .warnings p { margin: 4px 0; }
    .actions { display: flex; flex-wrap: wrap; gap: 10px; }
    .side { display: flex; flex-direction: column; gap: 14px; }
    .phone { border-radius: 28px; padding: 14px 12px 12px; display: flex; flex-direction: column; gap: 10px; border: 6px solid #1b1f1d; max-width: 320px; }
    .hero { padding: 14px; display: flex; flex-direction: column; gap: 4px; }
    .hero b { font-size: 22px; }
    .chip { align-self: flex-start; padding: 3px 9px; border-radius: 99px; font-size: 12px; font-weight: 700; }
    .pcard { padding: 12px; display: flex; flex-direction: column; gap: 3px; }
    .line1 { display: flex; justify-content: space-between; font-weight: 700; }
    .tag { padding: 1px 8px; border-radius: 8px; font-size: 11.5px; font-weight: 800; }
    .sep { height: 1px; margin: 6px 0; }
    .pfield { padding: 12px 14px; font-weight: 600; font-size: 14px; }
    .pbtn { padding: 14px; text-align: center; font-weight: 800; }
    .pdanger { padding: 10px; text-align: center; font-weight: 700; font-size: 13.5px; }
    .tabs { display: flex; gap: 4px; padding: 5px; border-radius: 18px; margin-top: 4px; }
    .tab { flex: 1; text-align: center; padding: 8px 4px; border-radius: 13px; font-size: 11.5px; font-weight: 800; position: relative; }
    .tab i { font-style: normal; color: #fff; border-radius: 9px; padding: 0 5px; font-size: 10px; margin-left: 2px; }
    .stats { width: 100%; border-collapse: collapse; font-size: 14px; }
    .stats th, .stats td { text-align: left; padding: 8px 10px; border-bottom: 1px solid var(--line); }
    .stats td:nth-child(n + 3), .stats th:nth-child(n + 3) { text-align: right; }
    .versions { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 10px; }
    .versions li { display: flex; justify-content: space-between; gap: 10px; align-items: flex-start; flex-wrap: wrap; }
    .versions li b { margin-left: 6px; }
    .vbtns { display: flex; gap: 6px; flex-wrap: wrap; }
  `,
})
export class DesignPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  readonly radiusLabels = RADIUS_LABELS;
  readonly meta = signal<UiMeta | null>(null);
  readonly versions = signal<UiVersion[]>([]);
  readonly busy = signal(false);
  readonly mode = signal<Mode>('light');
  readonly tab = signal<'theme' | 'screen' | 'menu' | 'content' | 'stats'>('theme');
  readonly stats = signal<UiStat[]>([]);
  readonly statsDays = signal(30);
  /** «Тексты и прочее», edited in place. */
  content: UiContent = emptyContent();
  readonly screenKey = signal('personal_home');
  readonly screenKeys = SCREENS;
  readonly slotTypes = ['banner', 'text', 'spacer'];
  readonly navKinds = [
    { key: 'personal' as const, title: 'Меню в «Моё»' },
    { key: 'family' as const, title: 'Меню в общих кругах' },
  ];

  /** Screens being edited, by key; a key not here keeps the app's built-in layout. Edited in place. */
  screens: Record<string, UiScreen> = {};
  /** Bottom menu by kind; a kind not set keeps the built-in menu. */
  nav: UiNav = {};
  linkDomains = '';
  readonly colorFn = (token: string): string => this.c(token);

  /** The draft being edited (null: not saved yet). */
  readonly draftId = signal<number | null>(null);
  readonly font = signal('manrope');
  readonly note = signal('');
  readonly radius = signal<ThemeRadius>({ card: 20, field: 14, button: 18, sheet: 30 });
  /** Only the colours changed from the app's built-in ones. */
  readonly colors = signal<{ light: Record<string, string>; dark: Record<string, string> }>({ light: {}, dark: {} });
  readonly gradients = signal<{ light: Record<string, UiGradient>; dark: Record<string, UiGradient> }>({ light: {}, dark: {} });
  readonly canPick = canPickFromScreen;
  readonly heroGradient = computed(() => this.gradients()[this.mode()]['hero'] ?? null);
  readonly heroBackground = computed(() => {
    const g = this.heroGradient();
    return g ? gradientCss(g) : this.c('hero');
  });

  readonly fontFamily = computed(() => {
    const name = FONT_LABELS[this.font()]?.split(' (')[0] ?? 'Manrope';
    return `'${name}', system-ui, sans-serif`;
  });

  readonly warnings = computed(() => {
    const m = this.meta();
    if (!m) return [];
    const result: string[] = [];
    const pairs: [string, string, string, number][] = [
      ['text', 'bg', 'основной текст на фоне экрана', 4.5],
      ['text', 'card', 'основной текст на карточке', 4.5],
      ['muted', 'card', 'второстепенный текст на карточке', 3],
      ['accFg', 'acc', 'текст на акцентной кнопке', 3],
      ['heroFg', 'hero', 'текст в шапке с суммой', 3],
      ['accInk', 'accSoft', 'выбранная вкладка', 3],
      ['warnInk', 'warn', 'текст предупреждения', 3],
    ];
    for (const mode of ['light', 'dark'] as Mode[]) {
      for (const [fg, bg, what, min] of pairs) {
        const a = this.colorOf(mode, fg);
        const b = this.colorOf(mode, bg);
        if (!HEX.test(a) || !HEX.test(b)) continue;
        const ratio = contrast(a, b);
        if (ratio < min) {
          result.push(`${mode === 'light' ? 'Светлая' : 'Тёмная'} тема: ${what} плохо читается (контраст ${ratio.toFixed(1)}:1, нужно от ${min}:1).`);
        }
      }
    }
    for (const mode of ['light', 'dark'] as Mode[]) {
      for (const [t, v] of Object.entries(this.colors()[mode])) {
        if (!HEX.test(v)) result.push(`Цвет «${this.label(t)}» записан неверно: нужен вид #RRGGBB или #RRGGBBAA.`);
      }
    }
    return result;
  });

  constructor() {
    Promise.all([this.api.uiMeta(), this.api.uiVersions()])
      .then(([meta, versions]) => {
        this.meta.set(meta);
        this.versions.set(versions);
        const published = versions.find((v) => v.status === 'published');
        const draft = workingDraft(versions, published);
        if (draft) this.edit(draft);
        else this.startFrom(published ?? null);
      })
      .catch((e: unknown) => this.toasts.error(e));
  }

  label(token: string): string {
    return TOKEN_LABELS[token] ?? token;
  }

  fontLabel(font: string): string {
    return FONT_LABELS[font] ?? font;
  }

  status(v: UiVersion) {
    return STATUS[v.status];
  }

  when(v: UiVersion): string {
    return formatDateTime(v.published_at ?? v.updated_at);
  }

  valid(value: string): boolean {
    return HEX.test(value);
  }

  private colorOf(mode: Mode, token: string): string {
    return this.colors()[mode][token] ?? this.meta()?.defaults[mode][token] ?? '#000000';
  }

  value(token: string): string {
    return this.colorOf(this.mode(), token);
  }

  /** CSS colour of a token in the current mode, for the preview. */
  c(token: string): string {
    const v = this.value(token);
    return HEX.test(v) ? css(v) : 'transparent';
  }

  isChanged(token: string): boolean {
    return token in this.colors()[this.mode()];
  }

  private setColor(token: string, value: string): void {
    const mode = this.mode();
    const def = this.meta()?.defaults[mode][token];
    this.colors.update((all) => {
      const next = { ...all[mode] };
      if (value.toUpperCase() === def?.toUpperCase()) delete next[token];
      else next[token] = value.toUpperCase();
      return { ...all, [mode]: next };
    });
  }

  /** The colour picker has no transparency: keep the alpha the token already had. */
  pickColor(token: string, rgb: string): void {
    const current = this.value(token);
    this.setColor(token, rgb + (current.length === 9 ? current.slice(7) : ''));
  }

  typeColor(token: string, raw: string): void {
    let v = raw.trim();
    if (v && !v.startsWith('#')) v = '#' + v;
    this.setColor(token, v);
  }

  reset(token: string): void {
    const mode = this.mode();
    this.colors.update((all) => {
      const next = { ...all[mode] };
      delete next[token];
      return { ...all, [mode]: next };
    });
  }

  openStats(): void {
    this.tab.set('stats');
    void this.loadStats(this.statsDays());
  }

  async loadStats(days: number): Promise<void> {
    this.statsDays.set(days);
    try {
      this.stats.set(await this.api.uiStats(days));
    } catch (e) {
      this.toasts.error(e);
    }
  }

  statPlace(screen: string): string {
    if (screen === 'announcement') return 'Экран-объявление';
    return SCREENS.find((s) => s.key === screen)?.label ?? screen;
  }

  /** The banner's title from the version being edited, else its id. */
  statTitle(screen: string, id: string): string {
    if (screen === 'announcement') return this.content.announcement?.id === id ? this.content.announcement.title : id;
    const block = this.screens[screen]?.blocks.find((b) => b.id === id);
    const title = block?.props?.['title'];
    return typeof title === 'string' && title ? title : id;
  }

  setGradient(token: string, g: UiGradient | null): void {
    const mode = this.mode();
    this.gradients.update((all) => {
      const next = { ...all[mode] };
      if (g) next[token] = g;
      else delete next[token];
      return { ...all, [mode]: next };
    });
  }

  setRadius(key: keyof ThemeRadius, value: number | string): void {
    const n = Math.max(0, Math.min(40, Math.round(Number(value) || 0)));
    this.radius.update((r) => ({ ...r, [key]: n }));
  }

  private body(): UiBody {
    const body: UiBody = {
      theme: { font: this.font(), radius: this.radius(), colors: this.colors(), gradients: this.gradients() },
    };
    if (Object.keys(this.screens).length) body.screens = this.screens;
    if (this.nav.personal || this.nav.family) body.nav = this.nav;
    const domains = this.linkDomains
      .split(/[\s,]+/)
      .map((d) => d.trim().toLowerCase())
      .filter(Boolean);
    if (domains.length) body.link_domains = domains;
    return { ...body, ...cleanContent(this.content) };
  }

  currentScreen() {
    return SCREENS.find((s) => s.key === this.screenKey()) ?? SCREENS[0];
  }

  customizeScreen(): void {
    const key = this.screenKey();
    const def = this.meta()?.screen_defaults[key];
    this.screens[key] = def ? structuredClone(def) : { blocks: [], fab: [] };
  }

  dropScreen(): void {
    delete this.screens[this.screenKey()];
  }

  navOf(kind: 'personal' | 'family'): UiNavTab[] | null {
    return this.nav[kind] ?? null;
  }

  setNav(kind: 'personal' | 'family', tabs: UiNavTab[] | null): void {
    this.nav = { ...this.nav, [kind]: tabs };
  }

  defaultsOf(kind: 'personal' | 'family'): UiNavTab[] {
    return structuredClone(this.meta()?.nav_defaults[kind] ?? []);
  }

  defaultLabels(kind: 'personal' | 'family'): string {
    return (this.meta()?.nav_defaults[kind] ?? []).map((t) => `«${t.label}»`).join(', ');
  }

  tabOptions(kind: 'personal' | 'family'): string[] {
    return kind === 'personal' ? ['list', 'reports', 'circle'] : ['list', 'my', 'reports', 'circle'];
  }

  iconLabel(icon: string): string {
    return ICON_LABELS[icon] ?? icon;
  }

  tabLabel(tab: string): string {
    return TAB_LABELS[tab] ?? tab;
  }

  moveTab(tabs: UiNavTab[], i: number, delta: number): void {
    const [t] = tabs.splice(i, 1);
    tabs.splice(i + delta, 0, t);
  }

  addTab(kind: 'personal' | 'family'): void {
    const tabs = this.nav[kind];
    if (!tabs) return;
    const free = this.tabOptions(kind).find((o) => !tabs.some((t) => t.tab === o));
    if (free) tabs.push({ tab: free, label: TAB_LABELS[free] ?? free });
  }

  private load(body: UiBody | null): void {
    const m = this.meta();
    this.font.set(body?.theme.font ?? 'manrope');
    this.radius.set({ ...(m?.radius_defaults ?? this.radius()), ...(body?.theme.radius ?? {}) });
    this.colors.set({ light: { ...(body?.theme.colors.light ?? {}) }, dark: { ...(body?.theme.colors.dark ?? {}) } });
    const g = body?.theme.gradients;
    this.gradients.set({ light: { ...(g?.light ?? {}) }, dark: { ...(g?.dark ?? {}) } });
    this.screens = structuredClone(body?.screens ?? {});
    this.nav = structuredClone(body?.nav ?? {});
    this.linkDomains = (body?.link_domains ?? []).join(', ');
    this.content = {
      texts: { ...(body?.texts ?? {}) },
      notice: body?.notice ? structuredClone(body.notice) : null,
      app_update: body?.app_update ? structuredClone(body.app_update) : null,
      announcement: body?.announcement ? structuredClone(body.announcement) : null,
      quick_defaults: structuredClone(body?.quick_defaults ?? []),
    };
  }

  edit(v: UiVersion): void {
    this.draftId.set(v.id);
    this.note.set(v.note ?? '');
    this.load(v.body);
  }

  /** A new, unsaved draft: from an existing version or from the app's built-in theme. */
  startFrom(v: UiVersion | null): void {
    this.draftId.set(null);
    this.note.set('');
    this.load(v?.body ?? null);
  }

  private async refresh(): Promise<void> {
    this.versions.set(await this.api.uiVersions());
  }

  private async persist(): Promise<UiVersion | null> {
    if (this.warnings().some((w) => w.includes('записан неверно'))) {
      this.toasts.show('Исправьте коды цветов, отмеченные красным', true);
      return null;
    }
    const note = this.note().trim() || null;
    const id = this.draftId();
    const saved = id ? await this.api.updateUiDraft(id, this.body(), note) : await this.api.createUiDraft(this.body(), note);
    this.draftId.set(saved.id);
    return saved;
  }

  async save(): Promise<void> {
    this.busy.set(true);
    try {
      const saved = await this.persist();
      if (saved) {
        await this.refresh();
        this.toasts.show(`Черновик сохранён. ${draftReach(saved.delivered)}`);
      }
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }

  async saveAndPublish(): Promise<void> {
    const extra = this.warnings().length ? '\n\nЕсть предупреждения о контрасте, текст может плохо читаться.' : '';
    if (!confirm(`Опубликовать дизайн для всех пользователей приложения?${extra}`)) return;
    this.busy.set(true);
    try {
      const saved = await this.persist();
      if (!saved) return;
      const published = await this.api.publishUiVersion(saved.id);
      this.draftId.set(null);
      await this.refresh();
      this.startFrom(published);
      this.toasts.show(`Опубликовано: ревизия ${published.revision}. ${publishReach(published.delivered)}`);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }

  async rollback(v: UiVersion): Promise<void> {
    if (!confirm(`Вернуть дизайн ревизии ${v.revision} для всех пользователей?`)) return;
    this.busy.set(true);
    try {
      const published = await this.api.publishUiVersion(v.id);
      await this.refresh();
      this.toasts.show(`Возвращено: теперь ревизия ${published.revision}`);
    } catch (e) {
      this.toasts.error(e);
    } finally {
      this.busy.set(false);
    }
  }

  async remove(v: UiVersion): Promise<void> {
    if (!confirm(`Удалить черновик №${v.id}?`)) return;
    try {
      await this.api.deleteUiDraft(v.id);
      if (this.draftId() === v.id) this.startFrom(this.versions().find((x) => x.status === 'published') ?? null);
      await this.refresh();
      this.toasts.show('Черновик удалён');
    } catch (e) {
      this.toasts.error(e);
    }
  }
}
