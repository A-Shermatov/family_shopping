import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

import { AdminApi } from '../../core/api.service';
import { Category } from '../../core/models';
import { Toasts } from '../../core/ui';

type ItemType = Category['item_type'];

interface Draft {
  name: string;
  item_type: ItemType;
  color: string;
  sort_order: number;
}

/** System categories offered to every circle by default. */
@Component({
  selector: 'app-categories',
  imports: [FormsModule],
  template: `
    <div class="page">
      <div class="page-head">
        <div>
          <h1>Категории</h1>
          <p class="muted">Системные категории товаров и услуг — их видят все круги. Круги могут добавлять и свои.</p>
        </div>
      </div>

      <section class="card">
        <h2>Новая категория</h2>
        <form class="form-row" (ngSubmit)="create()">
          <label class="field grow">Название <input class="input" name="name" [(ngModel)]="draft.name" required /></label>
          <label class="field">Тип
            <select class="input" name="type" [(ngModel)]="draft.item_type">
              @for (t of types; track t.value) { <option [value]="t.value">{{ t.label }}</option> }
            </select>
          </label>
          <label class="field">Цвет <input class="input color" type="color" name="color" [(ngModel)]="draft.color" /></label>
          <label class="field">Порядок <input class="input num" type="number" name="sort" [(ngModel)]="draft.sort_order" /></label>
          <button class="btn primary" type="submit">Добавить</button>
        </form>
      </section>

      <section class="card">
        <div class="table-wrap">
          <table class="table">
            <thead><tr><th>Название</th><th>Тип</th><th>Цвет</th><th>Порядок</th><th>Статус</th><th></th></tr></thead>
            <tbody>
              @for (c of categories(); track c.id) {
                <tr>
                  <td><input class="input" [ngModel]="c.name" (change)="rename(c, $any($event.target).value)" [attr.aria-label]="'Название ' + c.name" /></td>
                  <td>
                    <select class="input" [ngModel]="c.item_type" (ngModelChange)="save(c, { item_type: $event })" [attr.aria-label]="'Тип ' + c.name">
                      @for (t of types; track t.value) { <option [value]="t.value">{{ t.label }}</option> }
                    </select>
                  </td>
                  <td><input class="input color" type="color" [ngModel]="c.color ?? '#8A968E'" (change)="save(c, { color: $any($event.target).value })" [attr.aria-label]="'Цвет ' + c.name" /></td>
                  <td><input class="input num" type="number" [ngModel]="c.sort_order" (change)="save(c, { sort_order: +$any($event.target).value })" [attr.aria-label]="'Порядок ' + c.name" /></td>
                  <td><span class="pill" [class.ok]="!c.is_archived" [class.neutral]="c.is_archived">{{ c.is_archived ? 'Скрыта' : 'Активна' }}</span></td>
                  <td><button class="btn small" type="button" (click)="save(c, { is_archived: !c.is_archived })">{{ c.is_archived ? 'Показать' : 'Скрыть' }}</button></td>
                </tr>
              } @empty {
                <tr><td colspan="6" class="empty">Загрузка…</td></tr>
              }
            </tbody>
          </table>
        </div>
      </section>
    </div>
  `,
  styles: `
    .form-row { display: flex; flex-wrap: wrap; gap: 12px; align-items: flex-end; margin-top: 14px; }
    .grow { flex: 1 1 220px; }
    .color { width: 64px; padding: 4px; }
    .num { width: 90px; }
  `,
})
export class CategoriesPage {
  private readonly api = inject(AdminApi);
  private readonly toasts = inject(Toasts);

  readonly types: { value: ItemType; label: string }[] = [
    { value: 'product', label: 'Товар' },
    { value: 'service', label: 'Услуга' },
    { value: 'both', label: 'Товар и услуга' },
  ];
  readonly categories = signal<Category[]>([]);
  draft: Draft = { name: '', item_type: 'product', color: '#3BA55C', sort_order: 500 };

  constructor() {
    void this.load();
  }

  async load(): Promise<void> {
    try {
      this.categories.set(await this.api.categories());
    } catch (e) {
      this.toasts.error(e);
    }
  }

  async create(): Promise<void> {
    if (!this.draft.name.trim()) return;
    try {
      await this.api.createCategory({ ...this.draft, name: this.draft.name.trim(), color: this.draft.color.toUpperCase() });
      this.draft = { name: '', item_type: 'product', color: '#3BA55C', sort_order: 500 };
      this.toasts.show('Категория добавлена');
      await this.load();
    } catch (e) {
      this.toasts.error(e);
    }
  }

  rename(c: Category, name: string): void {
    if (name.trim() && name.trim() !== c.name) void this.save(c, { name: name.trim() });
  }

  async save(c: Category, change: Partial<Category>): Promise<void> {
    if (typeof change.color === 'string') change = { ...change, color: change.color.toUpperCase() };
    try {
      const updated = await this.api.updateCategory(c.id, change);
      this.categories.update((list) => list.map((x) => (x.id === c.id ? updated : x)));
      this.toasts.show('Сохранено');
    } catch (e) {
      this.toasts.error(e);
      await this.load();
    }
  }
}
