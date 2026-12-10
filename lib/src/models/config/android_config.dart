import 'package:flutter/foundation.dart';

/// Configuration class for Android platform.
@immutable
class AndroidConfig {
  /// Asset path of the MSAL JSON configuration file. Optional: when null,
  /// native MSAL defaults are used together with [config].
  final String? configFilePath;

  /// MSAL configuration written in Dart, using the same keys as the JSON
  /// configuration file (e.g. `authorities`, `authorization_user_agent`).
  /// Its top-level keys override the ones from [configFilePath].
  ///
  /// `client_id`, `redirect_uri` and `account_mode` are always set by the
  /// plugin, so they are not needed here.
  final Map<String, dynamic>? config;

  /// Redirect URI of android application. available in authentication settings
  /// in Azure portal.
  final String redirectUri;

  const AndroidConfig({
    this.configFilePath,
    this.config,
    required this.redirectUri,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AndroidConfig &&
          other.configFilePath == configFilePath &&
          mapEquals(other.config, config) &&
          other.redirectUri == redirectUri;

  @override
  int get hashCode => Object.hash(configFilePath, redirectUri);
}
