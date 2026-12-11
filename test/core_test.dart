import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:msal_auth/msal_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('msal_auth');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final isApple = Platform.isIOS || Platform.isMacOS;

  final account = <Object?, Object?>{'id': '1', 'username': 'u', 'name': 'n'};
  final resultJson = <String, dynamic>{
    'accessToken': 'token',
    'authenticationScheme': 'Bearer',
    'expiresOn': 1000,
    'idToken': null,
    'authority': 'https://login.microsoftonline.com/common',
    'tenantId': null,
    'scopes': ['user.read'],
    'correlationId': null,
    'account': account,
  };

  late List<MethodCall> calls;

  /// Answers every call with [reply], or throws it if it is an exception.
  void mock(Object? reply) {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (reply is PlatformException) throw reply;
      return reply;
    });
  }

  final error = PlatformException(
    code: 'UI_REQUIRED',
    message: 'need ui',
    details: {'correlationId': 'c1', 'oauthError': 'invalid_grant'},
  );

  Matcher throwsMsal<T extends MsalException>() => throwsA(
        isA<T>()
            .having((e) => e.message, 'message', 'need ui')
            .having((e) => e.correlationId, 'correlationId', 'c1'),
      );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('PublicClientApplication', () {
    test('acquireToken sends arguments and decodes the result', () async {
      mock(resultJson);
      const webView = CustomWebViewConfig(title: 'T');

      final result = await PublicClientApplication().acquireToken(
        scopes: ['user.read'],
        prompt: Prompt.login,
        loginHint: 'a@b.c',
        authority: 'https://auth',
        customWebViewConfig: webView,
      );

      expect(result, AuthenticationResult.fromJson(resultJson));
      expect(calls.single.method, 'acquireToken');
      expect(calls.single.arguments, {
        'scopes': ['user.read'],
        'prompt': 'login',
        'loginHint': 'a@b.c',
        'authority': 'https://auth',
        'broker': 'msAuthenticator',
        if (isApple) 'customWebViewConfig': webView.toJson(),
      });
    });

    test('acquireToken maps PlatformException', () async {
      mock(error);
      await expectLater(
        PublicClientApplication().acquireToken(scopes: ['user.read']),
        throwsMsal<MsalUiRequiredException>(),
      );
    });

    test('acquireTokenSilent sends arguments', () async {
      mock(resultJson);

      final result = await PublicClientApplication().acquireTokenSilent(
        scopes: ['user.read'],
        identifier: 'id',
        authority: 'https://auth',
        forceRefresh: true,
      );

      expect(result.accessToken, 'token');
      expect(calls.single.method, 'acquireTokenSilent');
      expect(calls.single.arguments, {
        'scopes': ['user.read'],
        'identifier': 'id',
        'authority': 'https://auth',
        'forceRefresh': true,
      });
    });

    test('acquireTokenSilent maps PlatformException', () async {
      mock(error);
      await expectLater(
        PublicClientApplication().acquireTokenSilent(scopes: ['user.read']),
        throwsMsal<MsalUiRequiredException>(),
      );
    });

    test('isSharedDevice returns the platform bool', () async {
      mock(true);
      expect(await PublicClientApplication().isSharedDevice(), isTrue);
      expect(calls.single.method, 'isSharedDevice');
    });

    test('isSharedDevice maps PlatformException', () async {
      mock(error);
      await expectLater(
        PublicClientApplication().isSharedDevice(),
        throwsMsal<MsalUiRequiredException>(),
      );
    });
  });

  group('SingleAccountPca', () {
    test('create sends createSingleAccountPca', () async {
      mock(null);
      const apple = AppleConfig(
        authority: 'https://auth',
        authorityType: AuthorityType.b2c,
        broker: Broker.webView,
        redirectUri: 'msauth://x',
        keychainSharingGroup: 'group',
        clientCapabilities: ['ProtApp'],
        prefersEphemeralWebBrowserSession: true,
      );

      final pca = await SingleAccountPca.create(
        clientId: 'client',
        appleConfig: apple,
        androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
      );

      expect(pca, isA<SingleAccountPca>());
      expect(calls.single.method, 'createSingleAccountPca');
      if (isApple) {
        expect(calls.single.arguments, {
          'clientId': 'client',
          'authority': 'https://auth',
          'authorityType': 'b2c',
          'redirectUri': 'msauth://x',
          'keychainSharingGroup': 'group',
          'clientCapabilities': ['ProtApp'],
          'broker': 'webView',
          'prefersEphemeralWebBrowserSession': true,
        });
      }
    });

    test('create maps PlatformException', () async {
      mock(PlatformException(code: 'PCA_INIT', message: 'boom'));
      await expectLater(
        SingleAccountPca.create(
          clientId: 'client',
          appleConfig: const AppleConfig(),
          androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
        ),
        throwsA(
          isA<MsalPcaInitException>().having((e) => e.message, 'm', 'boom'),
        ),
      );
    });

    test('currentAccount decodes the account', () async {
      final pca = await _single();
      mock(account);

      expect(
        await pca.currentAccount,
        const Account(id: '1', username: 'u', name: 'n'),
      );
      expect(calls.single.method, 'currentAccount');
    });

    test('currentAccount maps PlatformException', () async {
      final pca = await _single();
      mock(PlatformException(code: 'NO_CURRENT_ACCOUNT', message: 'none'));
      await expectLater(
        pca.currentAccount,
        throwsA(isA<MsalNoCurrentAccountException>()),
      );
    });

    test('signOut returns the platform result', () async {
      final pca = await _single();
      mock(true);
      expect(await pca.signOut(), isTrue);
      expect(calls.single.method, 'signOut');
    });

    test('signOut returns false when the platform returns null', () async {
      final pca = await _single();
      mock(null);
      expect(await pca.signOut(), isFalse);
    });

    test('signOut maps PlatformException', () async {
      final pca = await _single();
      mock(error);
      await expectLater(pca.signOut(), throwsMsal<MsalUiRequiredException>());
    });

    test('acquireTokenSilent works without identifier', () async {
      final pca = await _single();
      mock(resultJson);
      await pca.acquireTokenSilent(scopes: ['user.read']);
      expect((calls.single.arguments as Map)['identifier'], isNull);
    });
  });

  group('MultipleAccountPca', () {
    test('create sends createMultipleAccountPca', () async {
      mock(null);
      final pca = await MultipleAccountPca.create(
        clientId: 'client',
        appleConfig: const AppleConfig(),
        androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
      );

      expect(pca, isA<MultipleAccountPca>());
      expect(calls.single.method, 'createMultipleAccountPca');
      if (isApple) {
        expect(calls.single.arguments, {
          'clientId': 'client',
          'authority': null,
          'authorityType': 'aad',
          'redirectUri': null,
          'keychainSharingGroup': null,
          'clientCapabilities': null,
          'broker': 'msAuthenticator',
          'prefersEphemeralWebBrowserSession': false,
        });
      }
    });

    test('create maps PlatformException', () async {
      mock(PlatformException(code: 'PCA_INIT', message: 'boom'));
      await expectLater(
        MultipleAccountPca.create(
          clientId: 'client',
          appleConfig: const AppleConfig(),
          androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
        ),
        throwsA(isA<MsalPcaInitException>()),
      );
    });

    test('getAccount sends identifier and decodes', () async {
      final pca = await _multiple();
      mock(account);
      expect(
        await pca.getAccount(identifier: '1'),
        const Account(id: '1', username: 'u', name: 'n'),
      );
      expect(calls.single.method, 'getAccount');
      expect(calls.single.arguments, '1');
    });

    test('getAccount maps PlatformException', () async {
      final pca = await _multiple();
      mock(error);
      await expectLater(
        pca.getAccount(identifier: '1'),
        throwsMsal<MsalUiRequiredException>(),
      );
    });

    test('getAccounts decodes untyped nested maps', () async {
      final pca = await _multiple();
      mock([
        account,
        <Object?, Object?>{'id': '2', 'username': null, 'name': null},
      ]);
      expect(await pca.getAccounts(), const [
        Account(id: '1', username: 'u', name: 'n'),
        Account(id: '2', username: null, name: null),
      ]);
      expect(calls.single.method, 'getAccounts');
    });

    test('getAccounts maps PlatformException', () async {
      final pca = await _multiple();
      mock(error);
      await expectLater(
        pca.getAccounts(),
        throwsMsal<MsalUiRequiredException>(),
      );
    });

    test('removeAccount sends identifier and returns result', () async {
      final pca = await _multiple();
      mock(true);
      expect(await pca.removeAccount(identifier: '1'), isTrue);
      expect(calls.single.method, 'removeAccount');
      expect(calls.single.arguments, '1');
    });

    test('removeAccount returns false when the platform returns null',
        () async {
      final pca = await _multiple();
      mock(null);
      expect(await pca.removeAccount(identifier: '1'), isFalse);
    });

    test('removeAccount maps PlatformException', () async {
      final pca = await _multiple();
      mock(error);
      await expectLater(
        pca.removeAccount(identifier: '1'),
        throwsMsal<MsalUiRequiredException>(),
      );
    });

    test('acquireTokenSilent asserts identifier in multiple mode', () async {
      final pca = await _multiple();
      mock(resultJson);
      expect(
        () => pca.acquireTokenSilent(scopes: ['user.read']),
        throwsA(isA<AssertionError>()),
      );
      expect(calls, isEmpty);
    });
  });

  test('empty scopes are rejected', () {
    expect(
      () => PublicClientApplication().acquireToken(scopes: []),
      throwsA(isA<AssertionError>()),
    );
    expect(
      () => PublicClientApplication().acquireTokenSilent(scopes: []),
      throwsA(isA<AssertionError>()),
    );
  });
}

Future<SingleAccountPca> _single() => _withNullHandler(
      () => SingleAccountPca.create(
        clientId: 'client',
        appleConfig: const AppleConfig(),
        androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
      ),
    );

Future<MultipleAccountPca> _multiple() => _withNullHandler(
      () => MultipleAccountPca.create(
        clientId: 'client',
        appleConfig: const AppleConfig(),
        androidConfig: const AndroidConfig(redirectUri: 'msauth://x'),
      ),
    );

/// Creates a PCA against a channel that accepts the create call.
Future<T> _withNullHandler<T>(Future<T> Function() create) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('msal_auth'),
    (call) async => null,
  );
  return create();
}
