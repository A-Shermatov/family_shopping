# Мобильное приложение «Харид» (Flutter)

iOS и Android, одна кодовая база. Riverpod, go_router, Dio (обновление JWT), Firebase Cloud Messaging.
Дизайн — по макету: светлая и тёмная тема, «как в системе» по умолчанию.

## Первый запуск

В репозитории только `lib/`, `test/` и `pubspec.yaml`. Платформенные папки сгенерируйте один раз:

```bash
cd mobile
flutter create . --org tj.family --project-name family_shopping --platforms android,ios
flutter pub get
bash tool/apply_branding.sh                                     # имя «Харид», иконка и иконка пушей
flutter run                                                    # сервер по умолчанию: https://indiscreetly-exaggerated-bryanna.ngrok-free.dev
flutter run --dart-define=API_BASE_URL=http://10.0.2.2/api/v1   # эмулятор Android -> nginx на вашем компьютере
```

`flutter create` не трогает существующие файлы в `lib/`.

`tool/apply_branding.sh` ставит подпись «Харид» под иконкой, иконку приложения (исходники в `assets/icon/`),
белую иконку для пушей и включает desugaring в `android/app/build.gradle(.kts)` — без него не собирается
`flutter_local_notifications`, которая убирает уведомления из шторки после просмотра списка. Если платформенные папки уже есть, достаточно запустить только его и пересобрать APK.

### Адрес сервера

Сервер выбирается в самом приложении: «Сервер» внизу экрана входа или «Профиль и настройки» → «Подключение».
Можно ввести `family.example.com` (будет https) или `http://192.168.1.10` — путь `/api/v1` добавляется сам,
перед сохранением приложение проверяет, что сервер отвечает. Смена сервера выходит из аккаунта.

`--dart-define=API_BASE_URL=...` задаёт только адрес по умолчанию для новой установки.

### Настройки платформ после `flutter create`

**Android** (`android/app/src/main/AndroidManifest.xml`):
- если сервер доступен только по `http://` (например, по IP в локальной сети), добавьте в `<application>`:
  `android:usesCleartextTraffic="true"`. С https это не нужно;
- `minSdkVersion` не ниже 23 (`android/app/build.gradle`).

**iOS** (`ios/Runner/Info.plist`):
- для серверов по `http://` — `NSAppTransportSecurity` → `NSAllowsArbitraryLoads` = `true` (с https не нужно);
- `NSCameraUsageDescription` — «Чтобы сфотографировать чек»;
- `NSPhotoLibraryUsageDescription` — «Чтобы прикрепить фото чека».

### Пуш-уведомления (Firebase)

Без настройки Firebase приложение работает, просто без пушей.

1. Создайте проект в Firebase Console, добавьте Android- и iOS-приложения (`tj.family.family_shopping`).
2. `dart pub global activate flutterfire_cli && flutterfire configure` — положит `google-services.json`
   и `GoogleService-Info.plist` и подключит плагины Gradle.
3. iOS: в Xcode включите Push Notifications и Background Modes → Remote notifications, загрузите APNs-ключ в Firebase.
4. На сервере: сервисный аккаунт Firebase → `secrets/fcm.json`, в `.env` — `PUSH_PROVIDER=fcm` и `FCM_PROJECT_ID`.

## Google Play

`tool/apply_branding.sh` в конце запускает `tool/apply_play_release.sh`: release подписывается upload-ключом
из `android/key.properties`, `targetSdk` не ниже 36, `minSdk` не ниже 23. Ключ и `key.properties` в git не попадают.

Один раз создать upload-ключ (храните его и пароль в надёжном месте, вне репозитория):

```bash
mkdir -p ~/keys
keytool -genkeypair -v -keystore ~/keys/kharid-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
cat > android/key.properties <<EOP
storePassword=<пароль>
keyPassword=<пароль>
keyAlias=upload
storeFile=$HOME/keys/kharid-upload.jks
EOP
```

Сборка для Google Play (перед каждой загрузкой поднимите число после `+` в `version:` в `pubspec.yaml`):

```bash
bash tool/apply_branding.sh
flutter build appbundle --release   # build/app/outputs/bundle/release/app-release.aab
```

Страницы для Google Play (политика конфиденциальности и удаление аккаунта) лежат в `docs/` и публикуются через GitHub Pages.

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
