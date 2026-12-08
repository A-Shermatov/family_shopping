import { Injectable, signal } from '@angular/core';

import { errorMessage } from './api.service';

export interface Toast {
  id: number;
  text: string;
  error: boolean;
}

@Injectable({ providedIn: 'root' })
export class Toasts {
  private seq = 0;
  readonly list = signal<Toast[]>([]);

  show(text: string, error = false): void {
    const toast = { id: ++this.seq, text, error };
    this.list.update((l) => [...l, toast]);
    setTimeout(() => this.list.update((l) => l.filter((t) => t.id !== toast.id)), error ? 6000 : 3500);
  }

  error(err: unknown): void {
    this.show(errorMessage(err), true);
  }
}

export type ThemeChoice = 'system' | 'light' | 'dark';

@Injectable({ providedIn: 'root' })
export class ThemeService {
  readonly choice = signal<ThemeChoice>((localStorage.getItem('fs_admin_theme') as ThemeChoice | null) ?? 'system');

  constructor() {
    this.apply(this.choice());
  }

  set(choice: ThemeChoice): void {
    this.choice.set(choice);
    localStorage.setItem('fs_admin_theme', choice);
    this.apply(choice);
  }

  private apply(choice: ThemeChoice): void {
    const root = document.documentElement;
    if (choice === 'system') delete root.dataset['theme'];
    else root.dataset['theme'] = choice;
  }
}

const money = new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 });
const dateTime = new Intl.DateTimeFormat('ru-RU', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const dateOnly = new Intl.DateTimeFormat('ru-RU', { day: 'numeric', month: 'long', year: 'numeric' });

export function formatMoney(value: string | number | null | undefined): string {
  if (value === null || value === undefined || value === '') return '—';
  return money.format(Number(value));
}

export function formatDateTime(value: string | null | undefined): string {
  return value ? dateTime.format(new Date(value)) : '—';
}

export function formatDate(value: string | null | undefined): string {
  return value ? dateOnly.format(new Date(value)) : '—';
}

/** "+992901234567" -> "+992 90 123 45 67" */
export function formatPhone(phone: string): string {
  const m = /^\+992(\d{2})(\d{3})(\d{2})(\d{2})$/.exec(phone);
  return m ? `+992 ${m[1]} ${m[2]} ${m[3]} ${m[4]}` : phone;
}

export const ROLE_LABELS: Record<string, string> = { owner: 'владелец', admin: 'администратор', member: 'участник' };

export const ACTION_LABELS: Record<string, string> = {
  'user.block': 'Блокировка',
  'user.unblock': 'Разблокировка',
  'user.reset_sessions': 'Сброс сессий',
  'user.reset_password': 'Сброс пароля',
  'user.temporary_password': 'Временный пароль',
  'user.set_platform_admin': 'Права администратора',
  'circle.transfer_owner': 'Смена владельца',
  'circle.archive': 'Круг в архив',
  'circle.unarchive': 'Круг из архива',
  'circle.delete': 'Удаление круга',
  'category.create': 'Новая категория',
  'category.update': 'Категория изменена',
  'item.delete': 'Удаление заявки',
  'expense.delete': 'Удаление расхода',
  'receipt.delete': 'Удаление чека',
  'settings.update': 'Лимиты изменены',
  'broadcast.send': 'Рассылка',
};
