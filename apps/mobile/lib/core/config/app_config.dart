class AppConfig {
  static const supabaseUrl = 'https://etiyqwwqyvhchyvdneme.supabase.co';
  static const supabasePublishableKey = 'sb_publishable_bJHGwexwO6EQzPHy8iEZLg_LN1VA0gd';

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
