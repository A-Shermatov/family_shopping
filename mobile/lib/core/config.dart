/// Build-time configuration.
///
/// The default server is the backend published through ngrok (static domain).
/// Another server for a build: flutter build apk --dart-define=API_BASE_URL=http://10.0.2.2/api/v1
/// (10.0.2.2 = the computer from the Android emulator). In the app it can also be
/// changed in Настройки → Сервер.
class AppConfig {
  const AppConfig._();

  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://indiscreetly-exaggerated-bryanna.ngrok-free.dev/api/v1',
  );
}
