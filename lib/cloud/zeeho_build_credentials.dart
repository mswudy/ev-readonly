/// Application-level ZEEHO credentials injected at build time.
///
/// The repository never stores these values. Release builds receive them from
/// GitHub Actions secrets through `--dart-define` flags, so a released IPA can
/// go straight to SMS login while the public source stays clean. A local build
/// without the defines falls back to the credential screen in the app.
///
/// These are app-level signing credentials (not the user's account token or
/// phone number). Account tokens, user id and the user's own credential
/// overrides live in the iOS Keychain only.
class ZeehoBuildCredentials {
  const ZeehoBuildCredentials({
    this.appId = '',
    this.appSecret = '',
    this.basic = '',
    this.h5AppId = '',
    this.h5AppSecret = '',
  });

  final String appId;
  final String appSecret;
  final String basic;
  final String h5AppId;
  final String h5AppSecret;

  bool get hasAppCredentials =>
      appId.trim().isNotEmpty &&
      appSecret.trim().isNotEmpty &&
      basic.trim().isNotEmpty;

  bool get hasH5Credentials =>
      h5AppId.trim().isNotEmpty && h5AppSecret.trim().isNotEmpty;

  /// Values compiled into this build. All empty unless the build was invoked
  /// with the corresponding `--dart-define` flags.
  static const ZeehoBuildCredentials current = ZeehoBuildCredentials(
    appId: String.fromEnvironment('ZEEHO_APP_ID'),
    appSecret: String.fromEnvironment('ZEEHO_APP_SECRET'),
    basic: String.fromEnvironment('ZEEHO_BASIC'),
    h5AppId: String.fromEnvironment('ZEEHO_H5_APP_ID'),
    h5AppSecret: String.fromEnvironment('ZEEHO_H5_APP_SECRET'),
  );

  @override
  String toString() =>
      'ZeehoBuildCredentials(app: ${hasAppCredentials ? '<set>' : '<unset>'}, '
      'h5: ${hasH5Credentials ? '<set>' : '<unset>'})';
}
