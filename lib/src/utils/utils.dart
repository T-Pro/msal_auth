import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/models.dart';

final class Utils {
  Utils._();

  /// Creates the arguments for creating public client application.
  /// Argument map will be passed to the native side.
  static Future<Map<String, dynamic>> createPcaArguments({
    required String clientId,
    required bool singleAccount,
    AndroidConfig? androidConfig,
    AppleConfig? appleConfig,
  }) async {
    final arguments = <String, dynamic>{};
    if (Platform.isAndroid) {
      assert(androidConfig != null, 'Android config can not be null');
      arguments['config'] = await createAndroidConfig(
        clientId: clientId,
        singleAccount: singleAccount,
        androidConfig: androidConfig!,
      );
    } else if (Platform.isIOS || Platform.isMacOS) {
      assert(appleConfig != null, 'Apple config can not be null');
      arguments.addAll({
        'clientId': clientId,
        'authority': appleConfig!.authority,
        'authorityType': appleConfig.authorityType.name,
        'redirectUri': appleConfig.redirectUri,
        'keychainSharingGroup': appleConfig.keychainSharingGroup,
        'clientCapabilities': appleConfig.clientCapabilities,
        'broker': appleConfig.broker.name,
        'prefersEphemeralWebBrowserSession':
            appleConfig.prefersEphemeralWebBrowserSession,
      });
    }
    return arguments;
  }

  /// Builds the MSAL configuration for Android: the optional JSON asset,
  /// then [AndroidConfig.config], then the values the plugin always sets.
  /// Anything left out falls back to the native MSAL defaults.
  static Future<Map<String, dynamic>> createAndroidConfig({
    required String clientId,
    required bool singleAccount,
    required AndroidConfig androidConfig,
  }) async {
    final path = androidConfig.configFilePath;
    return {
      if (path != null)
        ...json.decode(await rootBundle.loadString(path))
            as Map<String, dynamic>,
      ...?androidConfig.config,
      'client_id': clientId,
      'redirect_uri': androidConfig.redirectUri,
      'account_mode': singleAccount ? 'SINGLE' : 'MULTIPLE',
    };
  }
}
