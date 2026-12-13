class AppConfig {
  static const authBaseUrl = String.fromEnvironment(
    'HALAWIN_AUTH_URL',
    defaultValue:
        'https://ep-cool-hat-bgt0spae.neonauth.c-9.eu-central-1.aws.neon.tech/halawin/auth',
  );

  static const apiBaseUrl = String.fromEnvironment(
    'HALAWIN_API_URL',
    defaultValue:
        'https://br-cold-king-bgfpvel2-halawinapi.compute.c-9.eu-central-1.aws.neon.tech',
  );
}
