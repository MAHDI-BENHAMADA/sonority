class AppConfig {
  // Example: --dart-define=APP_BACKEND_URL=https://your-backend.example.com
  static const String backendBaseUrl = String.fromEnvironment(
    'APP_BACKEND_URL',
    defaultValue: '',
  );

  static bool get hasBackendUrl => backendBaseUrl.trim().isNotEmpty;
}