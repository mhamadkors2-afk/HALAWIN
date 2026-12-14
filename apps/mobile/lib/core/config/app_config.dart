class AppConfig {
  static const authBaseUrl = String.fromEnvironment(
    'HALAWIN_AUTH_URL',
    defaultValue:
        'https://etiyqwwqyvhchyvdneme.supabase.co/auth/v1',
  );

  static const apiBaseUrl = String.fromEnvironment(
    'HALAWIN_API_URL',
    defaultValue:
        'https://etiyqwwqyvhchyvdneme.supabase.co/functions/v1/halawin-api',
  );
}
