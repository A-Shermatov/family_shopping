import { Component, input } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { UiContent, UiMeta } from '../../core/models';
import { ImageFieldComponent } from './color-tools';

/** The app's own words for each key, shown as the placeholder (keep in sync with the app). */
const TEXTS: Record<string, { label: string; builtIn: string; long?: boolean }> = {
  'shared_list.title': { label: 'Общий список: подпись в большой карточке', builtIn: 'Общий список' },
  'shared_list.empty_title': { label: 'Общий список пуст: заголовок', builtIn: 'Всё куплено' },
  'shared_list.empty_text': { label: 'Общий список пуст: подсказка', builtIn: 'Нажмите «+», чтобы добавить заявку' },
  'my_list.empty_title': { label: '«Мой список» пуст: заголовок', builtIn: 'Здесь пусто' },
  'my_list.empty_text': {
    label: '«Мой список» пуст: подсказка',
    builtIn: 'Отметьте позиции в общем списке и нажмите «Взять в работу» или добавьте что-то себе',
    long: true,
  },
  'personal_home.empty_title': { label: '«Обзор» в «Моё» без записей: заголовок', builtIn: 'Записей пока нет' },
  'personal_home.empty_text': {
    label: '«Обзор» в «Моё» без записей: подсказка',
    builtIn: 'Нажмите «Расход», «Приход» или быструю кнопку',
  },
  'reports.empty_title': { label: 'Отчёты круга без расходов', builtIn: 'Расходов за период нет' },
  'my_report.empty_title': { label: 'Отчёт «Моё» без расходов', builtIn: 'В этом месяце расходов нет' },
  'recurring.empty_title': { label: '«Повторяющиеся» пусто: заголовок', builtIn: 'Пока ничего не повторяется' },
  'recurring.empty_text': { label: '«Повторяющиеся» пусто: подсказка', builtIn: 'Выберите «Повторять» при добавлении' },
};

const NOTICE_TONES: Record<string, string> = {
  warn: 'Оранжевый (предупреждение)',
  danger: 'Красный (важно)',
  accent: 'Зелёный (новость)',
  neutral: 'Нейтральный',
};

const ROUTES: Record<string, string> = {
  '/list': 'Вкладка «Обзор» / «Список»',
  '/my': 'Вкладка «Мой список»',
  '/reports': 'Вкладка «Отчёты»',
  '/circle': 'Вкладка «Ещё» / «Круг»',
  '/settings': 'Настройки',
};

/** ISO time (UTC) → the value of <input type="datetime-local"> in this browser's time zone. */
function toLocalInput(iso: string | null | undefined): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function fromLocalInput(v: string): string | null {
  if (!v) return null;
  const d = new Date(v);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}

/** Texts of screens, the notice about works, the update request, the announcement and quick buttons. */
@Component({
  selector: 'app-content-editor',
  imports: [FormsModule, ImageFieldComponent],
  template: `
    @let c = content();
    <div class="row">
      <div class="card wide">
        <h2>Объявление о работах</h2>
        <p class="muted small">Строка над нижним меню на всех экранах, например «Сервер на обслуживании до 18:00». Пропадает сама после времени «до».</p>
        @if (c.notice; as n) {
          <label class="field wide-field">
            Текст
            <textarea class="input" rows="2" maxlength="300" [(ngModel)]="n.text" name="n-text"></textarea>
          </label>
          <div class="grid">
            <label class="field">
              Цвет
              <select class="input" [(ngModel)]="n.tone" name="n-tone">
                @for (t of toneKeys; track t) {
                  <option [value]="t">{{ tones[t] }}</option>
                }
              </select>
            </label>
            <label class="field">
              Показывать с
              <input class="input" type="datetime-local" [ngModel]="local(n.from)" (ngModelChange)="n.from = utc($event)" name="n-from" />
            </label>
            <label class="field">
              до
              <input class="input" type="datetime-local" [ngModel]="local(n.to)" (ngModelChange)="n.to = utc($event)" name="n-to" />
            </label>
          </div>
          <label class="check"><input type="checkbox" [(ngModel)]="n.dismissible" name="n-dis" /> Можно скрыть крестиком</label>
          <button type="button" class="btn ghost" (click)="c.notice = null">Убрать объявление</button>
        } @else {
          <button type="button" class="btn primary" (click)="c.notice = { text: '', tone: 'warn', dismissible: true }">Добавить объявление</button>
        }
      </div>

      <div class="card wide">
        <h2>Просьба обновиться</h2>
        <p class="muted small">
          Номер сборки: число после «+» в версии приложения (versionCode). Ниже минимальной приложение показывает только экран
          «Обновите приложение». Ниже рекомендуемой один раз предлагает обновиться. Работает в сборках с этой версии и новее.
          Домен ссылки должен быть в списке разрешённых на вкладке «Экраны».
        </p>
        @if (c.app_update; as u) {
          <div class="grid">
            <label class="field">
              Минимальная сборка
              <input class="input" type="number" min="1" [ngModel]="u.min_build" (ngModelChange)="u.min_build = num($event)" name="u-min" />
            </label>
            <label class="field">
              Рекомендуемая сборка
              <input class="input" type="number" min="1" [ngModel]="u.recommended_build" (ngModelChange)="u.recommended_build = num($event)" name="u-rec" />
            </label>
          </div>
          <label class="field wide-field">
            Ссылка на новую версию (https)
            <input class="input" maxlength="500" [(ngModel)]="u.url" name="u-url" placeholder="https://…/harid.apk" />
          </label>
          <label class="field wide-field">
            Текст (необязательно)
            <textarea class="input" rows="2" maxlength="300" [ngModel]="u.text ?? ''" (ngModelChange)="u.text = $event || null" name="u-text"></textarea>
          </label>
          <button type="button" class="btn ghost" (click)="c.app_update = null">Не просить обновиться</button>
        } @else {
          <button type="button" class="btn primary" (click)="c.app_update = { min_build: null, recommended_build: null, url: '', text: null }">Настроить</button>
        }
      </div>
    </div>

    <div class="row">
      <div class="card wide">
        <h2>Экран-объявление</h2>
        <p class="muted small">Показывается каждому один раз при открытии приложения, например о новой функции.</p>
        @if (c.announcement; as a) {
          <label class="field wide-field">
            Заголовок
            <input class="input" maxlength="120" [(ngModel)]="a.title" name="a-title" />
          </label>
          <label class="field wide-field">
            Текст
            <textarea class="input" rows="4" maxlength="1000" [(ngModel)]="a.text" name="a-text"></textarea>
          </label>
          <div class="field wide-field">
            Картинка (необязательно)
            <app-image-field [value]="a.image" (changed)="a.image = $event" />
          </div>
          <div class="grid">
            <label class="field">
              Кнопка (необязательно)
              <input class="input" maxlength="120" [ngModel]="a.button ?? ''" (ngModelChange)="a.button = $event || null" name="a-btn" />
            </label>
            <label class="field">
              По нажатию
              <select class="input" [ngModel]="actionKey(a)" (ngModelChange)="setAction(a, $event)" name="a-act">
                <option value="">Ничего, только закрыть</option>
                @for (r of routeKeys; track r) {
                  <option [value]="'navigate:' + r">{{ routes[r] }}</option>
                }
                <option value="open_url">Ссылка на сайт</option>
              </select>
            </label>
            @if (a.action?.type === 'open_url') {
              <label class="field">
                Адрес (https, домен из разрешённых)
                <input class="input" maxlength="500" [ngModel]="$any(a.action).url" (ngModelChange)="$any(a.action).url = $event" name="a-url" />
              </label>
            }
          </div>
          <div class="grid">
            <label class="field">
              Показывать с (дата)
              <input class="input" type="date" [ngModel]="a.show?.from ?? ''" (ngModelChange)="setShow(a, 'from', $event)" name="a-from" />
            </label>
            <label class="field">
              по
              <input class="input" type="date" [ngModel]="a.show?.to ?? ''" (ngModelChange)="setShow(a, 'to', $event)" name="a-to" />
            </label>
          </div>
          <div class="actions">
            <button type="button" class="btn" (click)="a.id = newId()" title="Тем, кто уже видел, покажется ещё раз">Показать снова всем</button>
            <button type="button" class="btn ghost" (click)="c.announcement = null">Убрать</button>
          </div>
        } @else {
          <button type="button" class="btn primary" (click)="c.announcement = { id: newId(), title: '', text: '' }">Добавить экран-объявление</button>
        }
      </div>

      <div class="card wide">
        <h2>Быстрые кнопки для новых пользователей</h2>
        <p class="muted small">С ними создаётся «Моё» у тех, кто откроет его впервые после публикации. У тех, кто уже пользуется, кнопки не меняются.</p>
        @for (q of c.quick_defaults; track $index; let i = $index) {
          <div class="qrow">
            <input class="input" maxlength="60" [(ngModel)]="q.title" [name]="'q-t' + i" placeholder="Обед" />
            <input class="input amount" inputmode="decimal" [(ngModel)]="q.amount" [name]="'q-a' + i" placeholder="25" />
            <select class="input" [ngModel]="q.category ?? ''" (ngModelChange)="q.category = $event || null" [name]="'q-c' + i">
              <option value="">Без категории</option>
              @for (cat of meta().personal_categories ?? []; track cat) {
                <option [value]="cat">{{ cat }}</option>
              }
            </select>
            <button type="button" class="btn small danger" (click)="c.quick_defaults.splice(i, 1)">Убрать</button>
          </div>
        }
        <button type="button" class="btn" [disabled]="c.quick_defaults.length >= 12" (click)="c.quick_defaults.push({ title: '', amount: '', category: null })">Добавить кнопку</button>
      </div>
    </div>

    <div class="card">
      <h2>Тексты экранов</h2>
      <p class="muted small">Пустое поле: в приложении остаются его собственные слова (они видны серым).</p>
      <div class="texts">
        @for (k of meta().text_keys ?? []; track k) {
          <label class="field">
            {{ textLabel(k) }}
            @if (textInfo(k)?.long) {
              <textarea class="input" rows="2" maxlength="200" [ngModel]="c.texts[k] ?? ''" (ngModelChange)="setText(k, $event)" [name]="'t-' + k" [placeholder]="textInfo(k)?.builtIn ?? ''"></textarea>
            } @else {
              <input class="input" maxlength="200" [ngModel]="c.texts[k] ?? ''" (ngModelChange)="setText(k, $event)" [name]="'t-' + k" [placeholder]="textInfo(k)?.builtIn ?? ''" />
            }
          </label>
        }
      </div>
    </div>
  `,
  styles: `
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; margin: 8px 0; }
    .texts { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 12px; }
    .check { display: flex; gap: 8px; align-items: center; margin: 8px 0; font-size: 13.5px; }
    .qrow { display: grid; grid-template-columns: 1fr 90px 1fr auto; gap: 8px; margin-bottom: 8px; align-items: center; }
    .actions { display: flex; gap: 8px; margin-top: 8px; }
    .wide-field { display: flex; flex-direction: column; margin: 6px 0; }
  `,
})
export class ContentEditorComponent {
  /** Edited in place, like the screens. */
  readonly content = input.required<UiContent>();
  readonly meta = input.required<UiMeta>();

  readonly tones = NOTICE_TONES;
  readonly toneKeys = Object.keys(NOTICE_TONES);
  readonly routes = ROUTES;
  readonly routeKeys = Object.keys(ROUTES);

  local = toLocalInput;
  utc = fromLocalInput;

  textInfo(k: string) {
    return TEXTS[k];
  }
  textLabel(k: string): string {
    return TEXTS[k]?.label ?? k;
  }

  setText(k: string, v: string): void {
    const texts = this.content().texts;
    if (v.trim()) texts[k] = v;
    else delete texts[k];
  }

  num(v: unknown): number | null {
    const n = Math.round(Number(v));
    return Number.isFinite(n) && n >= 1 ? n : null;
  }

  newId(): string {
    return 'a' + Date.now().toString(36);
  }

  actionKey(a: NonNullable<UiContent['announcement']>): string {
    const act = a.action;
    if (!act) return '';
    return act.type === 'navigate' ? `navigate:${act.route}` : 'open_url';
  }

  setAction(a: NonNullable<UiContent['announcement']>, key: string): void {
    if (!key) a.action = null;
    else if (key === 'open_url') a.action = { type: 'open_url', url: 'https://' };
    else a.action = { type: 'navigate', route: key.slice('navigate:'.length) };
  }

  setShow(a: NonNullable<UiContent['announcement']>, key: 'from' | 'to', v: string): void {
    const show = { ...(a.show ?? {}) };
    show[key] = v || null;
    a.show = show.from || show.to ? show : null;
  }
}
