# Мобильное приложение (Flutter)

iOS и Android, одна кодовая база. Riverpod, go_router, Dio (обновление JWT), Firebase Cloud Messaging.
Дизайн — по макету: светлая и тёмная тема, «как в системе» по умолчанию.

## Первый запуск

В репозитории только `lib/`, `test/` и `pubspec.yaml`. Платформенные папки сгенерируйте один раз:

```bash
cd mobile
flutter create . --org tj.family --project-name family_shopping --platforms android,ios
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2/api/v1   # эмулятор Android -> nginx на вашем компьютере
```

`flutter create` не трогает существующие файлы в `lib/`.

Для реального телефона укажите адрес сервера: `--dart-define=API_BASE_URL=https://ваш-домен/api/v1`.

### Настройки платформ после `flutter create`

**Android** (`android/app/src/main/AndroidManifest.xml`):
- для разработки по `http://` добавьте в `<application>`: `android:usesCleartextTraffic="true"` (в продакшене — только https);
- `minSdkVersion` не ниже 23 (`android/app/build.gradle`).

**iOS** (`ios/Runner/Info.plist`):
- `NSCameraUsageDescription` — «Чтобы сфотографировать чек»;
- `NSPhotoLibraryUsageDescription` — «Чтобы прикрепить фото чека».

### Пуш-уведомления (Firebase)

Без настройки Firebase приложение работает, просто без пушей.

1. Создайте проект в Firebase Console, добавьте Android- и iOS-приложения (`tj.family.family_shopping`).
2. `dart pub global activate flutterfire_cli && flutterfire configure` — положит `google-services.json`
   и `GoogleService-Info.plist` и подключит плагины Gradle.
3. iOS: в Xcode включите Push Notifications и Background Modes → Remote notifications, загрузите APNs-ключ в Firebase.
4. На сервере: сервисный аккаунт Firebase → `secrets/fcm.json`, в `.env` — `PUSH_PROVIDER=fcm` и `FCM_PROJECT_ID`.

## Структура

```
lib/
  core/        API-клиент, тема (цвета из макета), роутер, модели, общие виджеты, пуши
  features/
    auth/      вход и регистрация по телефону с SMS-кодом, восстановление пароля
    circles/   круги, приглашения, заявки на вступление, участники, подписи, блокировка
    items/     общий список, «мой список», новая заявка / себе в список
    expenses/  оформление покупки, покупки без заявки, отчёты, экспорт CSV
    settings/  профиль, тема, уведомления, выход
    shell/     нижнее меню
```

## Проверка

```bash
flutter analyze
flutter test
```
