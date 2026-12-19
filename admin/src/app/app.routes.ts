import { Routes } from '@angular/router';

import { adminGuard } from './core/auth.service';
import { ShellComponent } from './layout/shell.component';

export const routes: Routes = [
  { path: 'login', loadComponent: () => import('./pages/login/login.page').then((m) => m.LoginPage), title: 'Вход' },
  {
    path: '',
    component: ShellComponent,
    canActivate: [adminGuard],
    children: [
      { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
      { path: 'dashboard', loadComponent: () => import('./pages/dashboard/dashboard.page').then((m) => m.DashboardPage), title: 'Дашборд' },
      { path: 'users', loadComponent: () => import('./pages/users/users.page').then((m) => m.UsersPage), title: 'Пользователи' },
      { path: 'circles', loadComponent: () => import('./pages/circles/circles.page').then((m) => m.CirclesPage), title: 'Круги' },
      { path: 'categories', loadComponent: () => import('./pages/categories/categories.page').then((m) => m.CategoriesPage), title: 'Категории' },
      { path: 'settings', loadComponent: () => import('./pages/settings/settings.page').then((m) => m.SettingsPage), title: 'Лимиты и функции' },
      { path: 'design', loadComponent: () => import('./pages/design/design.page').then((m) => m.DesignPage), title: 'Дизайн приложения' },
      { path: 'broadcasts', loadComponent: () => import('./pages/broadcasts/broadcasts.page').then((m) => m.BroadcastsPage), title: 'Рассылки' },
      { path: 'audit', loadComponent: () => import('./pages/audit/audit.page').then((m) => m.AuditPage), title: 'Журнал аудита' },
    ],
  },
  { path: '**', redirectTo: '' },
];
