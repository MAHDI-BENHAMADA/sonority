class AppConfig {
  // Example: --dart-define=APP_BACKEND_URL=https://your-backend.example.com
  static const String backendBaseUrl = String.fromEnvironment(
    'APP_BACKEND_URL',
    defaultValue: '',
  );

  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  static const String assemblyaiApiKey = String.fromEnvironment(
    'ASSEMBLYAI_API_KEY',
    defaultValue: '',
  );

  static bool get hasBackendUrl => backendBaseUrl.trim().isNotEmpty;
  static bool get hasGeminiKey => geminiApiKey.trim().isNotEmpty;
  static bool get hasAssemblyaiKey => assemblyaiApiKey.trim().isNotEmpty;
}