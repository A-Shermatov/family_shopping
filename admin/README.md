# Админ-панель платформы (Angular)

Angular 22 + TypeScript, standalone-компоненты, сигналы, без zone.js. Работает с API `/api/v1/platform-admin/*`.
Вход — номер и пароль пользователя с флагом `is_platform_admin` (выдаётся `make make-admin PHONE=...`).

Разделы: дашборд (метрики, регистрации, DAU/MAU, расходы по валютам), пользователи (поиск, блокировка, сброс
сессий и пароля, права администратора), круги (участники, смена владельца, архив, удаление), системные категории,
лимиты и функции, push-рассылки, журнал аудита. Светлая и тёмная тема.

## Разработка

```bash
cd admin
npm install
npm start          # http://localhost:4200/admin/ , /api проксируется на http://localhost (docker compose)
npm run build      # dist/admin/browser
```

В Docker собирается отдельным образом и отдаётся общим nginx по адресу `/admin/`.
Токены хранятся в sessionStorage: закрыли вкладку — сессия админа закончилась.
