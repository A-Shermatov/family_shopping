/// Build-time configuration.
///
/// flutter run --dart-define=API_BASE_URL=https://family.example.com/api/v1
/// The default points the Android emulator at nginx on the host machine.
class AppConfig {
  const AppConfig._();

  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2/api/v1',
  );
}
