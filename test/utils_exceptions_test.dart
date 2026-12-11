// Exceptions are built without `const` on purpose so constructors run at
// runtime and count towards coverage.
// ignore_for_file: prefer_const_constructors

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:msal_auth/msal_auth.dart';
import 'package:msal_auth/src/utils/extensions.dart';
import 'package:msal_auth/src/utils/utils.dart';

MsalException convert(String code, [Object? details, String? message = 'm']) =>
    PlatformException(code: code, message: message, details: details)
        .convertToMsalException();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('exception toString', () {
    final cases = <MsalException, String>{
      MsalException(message: 'm', correlationId: 'c'):
          'MsalException { message: m, correlationId: c }',
      MsalArgumentException(
        argumentName: 'a',
        operationName: 'o',
        message: 'm',
        correlationId: 'c',
      ): 'MsalArgumentException { argumentName: a, operationName: o, message: m, correlationId: c }',
      MsalClientException(errorCode: 'e', message: 'm', correlationId: 'c'):
          'MsalClientException { errorCode: e, message: m, correlationId: c }',
      MsalDeclinedScopeException(
        grantedScopes: ['g'],
        declinedScopes: ['d'],
        message: 'm',
        correlationId: 'c',
      ): 'MsalDeclinedScopeException { grantedScopes: [g], declinedScopes: [d], message: m, correlationId: c }',
      MsalInsufficientDeviceStrengthException(message: 'm', correlationId: 'c'):
          'MsalInsufficientDeviceStrengthException { message: m, correlationId: c }',
      MsalInternalException(errorCode: 7, message: 'm', correlationId: 'c'):
          'MsalInternalException { errorCode: 7, message: m, correlationId: c }',
      MsalNoCurrentAccountException(message: 'm'):
          'MsalNoCurrentAccountException { message: m, correlationId: null }',
      MsalPcaInitException(message: 'm'): 'MsalPcaInitException { message: m }',
      MsalProtectionPolicyRequiredException(
        accountUpn: 'u',
        accountUserId: 'i',
        tenantId: 't',
        authorityUrl: 'a',
        message: 'm',
        correlationId: 'c',
      ): 'MsalProtectionPolicyRequiredException { accountUpn: u, accountUserId: i, tenantId: t, authorityUrl: a, message: m, correlationId: c }',
      MsalServerException(message: 'm', correlationId: 'c'):
          'MsalServerException { message: m, correlationId: c }',
      MsalServiceException(
        errorCode: 'e',
        httpStatusCode: 500,
        message: 'm',
        correlationId: 'c',
      ): 'MsalServiceException { errorCode: e, httpStatusCode: 500, message: m, correlationId: c }',
      MsalUiRequiredException(
        oauthSubErrorCode: 's',
        oauthError: 'e',
        oauthErrorDescription: 'd',
        message: 'm',
        correlationId: 'c',
      ): 'MsalUiRequiredException { oauthSubErrorCode: s, oauthError: e, oauthErrorDescription: d, message: m, correlationId: c }',
      MsalUnsupportedBrokerException(
        activeBrokerPackageName: 'p',
        message: 'm',
        correlationId: 'c',
      ): 'MsalUnsupportedBrokerException { activeBrokerPackageName: p, message: m, correlationId: c }',
      MsalUserCancelException(message: 'm', correlationId: 'c'):
          'MsalUserCancelException { message: m, correlationId: c }',
      MsalWorkplaceJoinRequiredException(message: 'm', correlationId: 'c'):
          'MsalWorkplaceJoinRequiredException { message: m, correlationId: c }',
    };

    for (final MapEntry(key: exception, value: expected) in cases.entries) {
      test(exception.runtimeType.toString(), () {
        expect(exception.toString(), expected);
        expect(exception, isA<Exception>());
      });
    }

    test('MsalException correlationId defaults to null', () {
      expect(MsalException(message: 'm').correlationId, isNull);
    });
  });

  group('PlatformException.convertToMsalException', () {
    // Native side sends Map<Object?, Object?>, not Map<String, dynamic>.
    const base = <Object?, Object?>{'correlationId': 'c'};

    test('USER_CANCEL', () {
      final e = convert('USER_CANCEL', base);
      expect(e, isA<MsalUserCancelException>());
      expect(e.message, 'm');
      expect(e.correlationId, 'c');
    });

    test('DECLINED_SCOPE', () {
      final e = convert('DECLINED_SCOPE', {
        ...base,
        'grantedScopes': <Object?>['a'],
        'declinedScopes': <Object?>['b', 'c'],
      }) as MsalDeclinedScopeException;
      expect(e.grantedScopes, ['a']);
      expect(e.declinedScopes, ['b', 'c']);
      expect(e.correlationId, 'c');
    });

    test('codes with required fields still map when details are missing', () {
      expect(
        convert('DECLINED_SCOPE', base),
        isA<MsalDeclinedScopeException>()
            .having((e) => e.grantedScopes, 'grantedScopes', isEmpty)
            .having((e) => e.declinedScopes, 'declinedScopes', isEmpty),
      );
      expect(
        convert('INVALID_ARGUMENT', base),
        isA<MsalArgumentException>()
            .having((e) => e.argumentName, 'argumentName', ''),
      );
      expect(
        convert('CLIENT_ERROR', base),
        isA<MsalClientException>().having((e) => e.errorCode, 'errorCode', ''),
      );
      expect(
        convert('SERVICE_ERROR', base),
        isA<MsalServiceException>()
            .having((e) => e.errorCode, 'errorCode', '')
            .having((e) => e.httpStatusCode, 'httpStatusCode', 0),
      );
      expect(
        convert('UNSUPPORTED_BROKER', base),
        isA<MsalUnsupportedBrokerException>()
            .having((e) => e.activeBrokerPackageName, 'package', ''),
      );
      expect(
        convert('INTERNAL_ERROR', base),
        isA<MsalInternalException>().having((e) => e.errorCode, 'errorCode', 0),
      );
    });

    test('PROTECTION_POLICY_REQUIRED', () {
      final e = convert('PROTECTION_POLICY_REQUIRED', {
        ...base,
        'accountUpn': 'u',
        'accountUserId': 'i',
        'tenantId': 't',
        'authorityUrl': 'a',
      }) as MsalProtectionPolicyRequiredException;
      expect(
        [e.accountUpn, e.accountUserId, e.tenantId, e.authorityUrl],
        ['u', 'i', 't', 'a'],
      );
      expect(e.correlationId, 'c');
    });

    test('UI_REQUIRED', () {
      final e = convert('UI_REQUIRED', {
        ...base,
        'oauthSubErrorCode': 's',
        'oauthError': 'e',
        'oauthErrorDescription': 'd',
      }) as MsalUiRequiredException;
      expect(
        [e.oauthSubErrorCode, e.oauthError, e.oauthErrorDescription],
        ['s', 'e', 'd'],
      );
    });

    test('UI_REQUIRED with optional fields missing', () {
      final e = convert('UI_REQUIRED') as MsalUiRequiredException;
      expect(e.oauthSubErrorCode, isNull);
      expect(e.correlationId, isNull);
    });

    test('INVALID_ARGUMENT', () {
      final e = convert('INVALID_ARGUMENT', {
        ...base,
        'argumentName': 'scopes',
        'operationName': 'acquireToken',
      }) as MsalArgumentException;
      expect(e.argumentName, 'scopes');
      expect(e.operationName, 'acquireToken');
    });

    test('CLIENT_ERROR', () {
      final e = convert('CLIENT_ERROR', {...base, 'errorCode': 'io_error'})
          as MsalClientException;
      expect(e.errorCode, 'io_error');
    });

    test('SERVICE_ERROR', () {
      final e = convert('SERVICE_ERROR', {
        ...base,
        'errorCode': 'access_denied',
        'httpStatusCode': 401,
      }) as MsalServiceException;
      expect(e.errorCode, 'access_denied');
      expect(e.httpStatusCode, 401);
    });

    test('UNSUPPORTED_BROKER', () {
      final e = convert('UNSUPPORTED_BROKER', {
        ...base,
        'activeBrokerPackageName': 'com.azure.authenticator',
      }) as MsalUnsupportedBrokerException;
      expect(e.activeBrokerPackageName, 'com.azure.authenticator');
    });

    test('INTERNAL_ERROR', () {
      final e = convert('INTERNAL_ERROR', {...base, 'internalErrorCode': -42})
          as MsalInternalException;
      expect(e.errorCode, -42);
      expect(e.correlationId, 'c');
    });

    final simple = <String, TypeMatcher<MsalException>>{
      'WORKPLACE_JOIN_REQUIRED': isA<MsalWorkplaceJoinRequiredException>(),
      'SERVER_ERROR': isA<MsalServerException>(),
      'INSUFFICIENT_DEVICE_STRENGTH':
          isA<MsalInsufficientDeviceStrengthException>(),
    };
    for (final MapEntry(key: code, value: matcher) in simple.entries) {
      test(code, () {
        final e = convert(code, base);
        expect(e, matcher);
        expect(e.correlationId, 'c');
      });
    }

    test('NO_CURRENT_ACCOUNT drops correlationId', () {
      final e = convert('NO_CURRENT_ACCOUNT', base);
      expect(e, isA<MsalNoCurrentAccountException>());
      expect(e.correlationId, isNull);
    });

    test('PCA_INIT', () {
      final e = convert('PCA_INIT', base);
      expect(e, isA<MsalPcaInitException>());
      expect(e.message, 'm');
    });

    test('unknown code falls back to base MsalException', () {
      final e = convert('SOMETHING_ELSE', base);
      expect(e.runtimeType, MsalException);
      expect(e.correlationId, 'c');
    });

    test('null message and non-map details', () {
      final e = convert('SOMETHING_ELSE', 'not a map', null);
      expect(e.message, '');
      expect(e.correlationId, isNull);
    });
  });

  group('Utils', () {
    const assetPath = 'assets/msal_config.json';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        final key = utf8.decode(message!.buffer.asUint8List());
        if (key != assetPath) return null;
        return ByteData.sublistView(
          utf8.encode(
            jsonEncode({
              'authorities': [
                {'type': 'AAD'},
              ],
              'authorization_user_agent': 'WEBVIEW',
              'client_id': 'from-asset',
              'account_mode': 'MULTIPLE',
            }),
          ),
        );
      });
    });

    tearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.clear();
    });

    test('asset values are overridden by config, then by plugin values',
        () async {
      final config = await Utils.createAndroidConfig(
        clientId: 'client',
        singleAccount: false,
        androidConfig: const AndroidConfig(
          configFilePath: assetPath,
          config: {'authorization_user_agent': 'BROWSER'},
          redirectUri: 'msauth://app/hash',
        ),
      );

      expect(config, {
        'authorities': [
          {'type': 'AAD'},
        ],
        'authorization_user_agent': 'BROWSER',
        'client_id': 'client',
        'redirect_uri': 'msauth://app/hash',
        'account_mode': 'MULTIPLE',
      });
    });

    test('missing asset propagates the load error', () async {
      await expectLater(
        Utils.createAndroidConfig(
          clientId: 'client',
          singleAccount: true,
          androidConfig: const AndroidConfig(
            configFilePath: 'assets/missing.json',
            redirectUri: 'r',
          ),
        ),
        throwsA(isA<FlutterError>()),
      );
    });

    test('createPcaArguments uses the host platform branch', () async {
      final args = await Utils.createPcaArguments(
        clientId: 'client',
        singleAccount: true,
        androidConfig: const AndroidConfig(
          configFilePath: assetPath,
          redirectUri: 'msauth://app/hash',
        ),
        appleConfig: const AppleConfig(
          authority: 'https://login.microsoftonline.com/common',
          redirectUri: 'msauth.app://auth',
          keychainSharingGroup: 'group',
          clientCapabilities: ['ProtApp'],
          prefersEphemeralWebBrowserSession: true,
        ),
      );

      if (Platform.isAndroid) {
        expect((args['config'] as Map)['client_id'], 'client');
      } else if (Platform.isIOS || Platform.isMacOS) {
        expect(args, {
          'clientId': 'client',
          'authority': 'https://login.microsoftonline.com/common',
          'authorityType': AuthorityType.aad.name,
          'redirectUri': 'msauth.app://auth',
          'keychainSharingGroup': 'group',
          'clientCapabilities': ['ProtApp'],
          'broker': Broker.msAuthenticator.name,
          'prefersEphemeralWebBrowserSession': true,
        });
      } else {
        expect(args, isEmpty);
      }
    });
  });
}
