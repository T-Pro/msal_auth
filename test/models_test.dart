import 'package:flutter_test/flutter_test.dart';
import 'package:msal_auth/msal_auth.dart';

/// Asserts [a] == [b] (with equal hashCode) and that each of [different]
/// differs from [a].
void expectEquality(Object a, Object b, List<Object> different) {
  expect(a, b);
  expect(a, a);
  expect(a.hashCode, b.hashCode);
  expect(a, isNot('other type'));
  for (final d in different) {
    expect(a, isNot(d));
  }
}

void main() {
  group('Account', () {
    const account = Account(id: '1', username: 'u', name: 'n');

    test('fromJson/toJson round trip', () {
      final json = {'id': '1', 'username': 'u', 'name': 'n'};
      final parsed = Account.fromJson(json);
      expect(parsed.id, '1');
      expect(parsed.username, 'u');
      expect(parsed.name, 'n');
      expect(parsed.toJson(), json);
    });

    test('null optional fields', () {
      final parsed = Account.fromJson(const {'id': '1'});
      expect(parsed.username, isNull);
      expect(parsed.name, isNull);
      expect(parsed.toJson(), {'id': '1', 'username': null, 'name': null});
    });

    test('equality and hashCode', () {
      expectEquality(
          account, const Account(id: '1', username: 'u', name: 'n'), [
        const Account(id: '2', username: 'u', name: 'n'),
        const Account(id: '1', username: 'x', name: 'n'),
        const Account(id: '1', username: 'u', name: 'x'),
      ]);
    });
  });

  group('AuthenticationResult', () {
    const account = Account(id: '1', username: 'u', name: 'n');
    final expiresOn = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    AuthenticationResult build({
      String accessToken = 'token',
      String authenticationScheme = 'Bearer',
      DateTime? expires,
      String? idToken = 'id',
      String authority = 'https://login.microsoftonline.com/common',
      String? tenantId = 'tenant',
      List<String> scopes = const ['user.read'],
      String? correlationId = 'corr',
      Account acc = account,
    }) =>
        AuthenticationResult(
          accessToken: accessToken,
          authenticationScheme: authenticationScheme,
          expiresOn: expires ?? expiresOn,
          idToken: idToken,
          authority: authority,
          tenantId: tenantId,
          scopes: scopes,
          correlationId: correlationId,
          account: acc,
        );

    final json = <String, dynamic>{
      'accessToken': 'token',
      'authenticationScheme': 'Bearer',
      'expiresOn': 1700000000000,
      'idToken': 'id',
      'authority': 'https://login.microsoftonline.com/common',
      'tenantId': 'tenant',
      'scopes': ['user.read'],
      'correlationId': 'corr',
      'account': {'id': '1', 'username': 'u', 'name': 'n'},
    };

    test('fromJson/toJson round trip', () {
      final parsed = AuthenticationResult.fromJson(json);
      expect(parsed, build());
      expect(parsed.expiresOn, expiresOn);
      expect(parsed.account, account);
      expect(parsed.toJson(), json);
      expect(AuthenticationResult.fromJson(parsed.toJson()), parsed);
    });

    test('fromJson accepts platform-typed collections and null fields', () {
      final parsed = AuthenticationResult.fromJson({
        ...json,
        'idToken': null,
        'tenantId': null,
        'correlationId': null,
        'scopes': const <Object?>['a', 'b'],
        'account': const <Object?, Object?>{'id': '1'},
      });
      expect(parsed.idToken, isNull);
      expect(parsed.tenantId, isNull);
      expect(parsed.correlationId, isNull);
      expect(parsed.scopes, ['a', 'b']);
      expect(
        parsed.account,
        const Account(id: '1', username: null, name: null),
      );
    });

    test('authorizationHeader', () {
      expect(build().authorizationHeader, 'Bearer token');
      expect(
        build(authenticationScheme: 'PoP').authorizationHeader,
        'PoP token',
      );
    });

    test('equality and hashCode', () {
      expectEquality(build(), build(scopes: ['user.read']), [
        build(accessToken: 'x'),
        build(authenticationScheme: 'PoP'),
        build(expires: DateTime.fromMillisecondsSinceEpoch(1)),
        build(idToken: null),
        build(authority: 'https://other'),
        build(tenantId: null),
        build(scopes: const []),
        build(scopes: const ['user.read', 'mail.read']),
        build(correlationId: null),
        build(acc: const Account(id: '2', username: 'u', name: 'n')),
      ]);
    });
  });

  group('MsalUser', () {
    const user = MsalUser(
      username: 'a@b.com',
      displayName: 'A B',
      accessToken: 'at',
      tokenCreatedAt: 100,
      tokenExpiresOn: 200,
      idToken: 'it',
    );

    test('fromJson reads token claim keys', () {
      final parsed = MsalUser.fromJson(const {
        'preferred_username': 'a@b.com',
        'name': 'A B',
        'access_token': 'at',
        'iat': 100,
        'exp': 200,
        'id_token': 'it',
      });
      expect(parsed, user);
    });

    test('fromJson defaults missing strings to empty', () {
      final parsed = MsalUser.fromJson(const {'exp': 200});
      expect(parsed.username, '');
      expect(parsed.displayName, '');
      expect(parsed.accessToken, '');
      expect(parsed.tokenCreatedAt, '');
      expect(parsed.tokenExpiresOn, 200);
      expect(parsed.idToken, '');
    });

    test('fromJson with no fields uses defaults', () {
      final empty = MsalUser.fromJson(const {});
      expect(empty.username, '');
      expect(empty.tokenExpiresOn, 0);
    });

    test('toJson round-trips through fromJson', () {
      expect(MsalUser.fromJson(user.toJson()!), user);
    });

    test('toJson', () {
      expect(user.toJson(), {
        'preferred_username': 'a@b.com',
        'name': 'A B',
        'access_token': 'at',
        'iat': 100,
        'exp': 200,
        'id_token': 'it',
      });
    });

    test('equality and hashCode', () {
      MsalUser copy({
        String username = 'a@b.com',
        String displayName = 'A B',
        String accessToken = 'at',
        Object tokenCreatedAt = 100,
        int tokenExpiresOn = 200,
        String idToken = 'it',
      }) =>
          MsalUser(
            username: username,
            displayName: displayName,
            accessToken: accessToken,
            tokenCreatedAt: tokenCreatedAt,
            tokenExpiresOn: tokenExpiresOn,
            idToken: idToken,
          );
      expectEquality(user, copy(), [
        copy(username: 'x'),
        copy(displayName: 'x'),
        copy(accessToken: 'x'),
        copy(tokenCreatedAt: 101),
        copy(tokenExpiresOn: 201),
        copy(idToken: 'x'),
      ]);
    });
  });

  group('AppleConfig', () {
    test('defaults', () {
      const config = AppleConfig();
      expect(config.authority, isNull);
      expect(config.authorityType, AuthorityType.aad);
      expect(config.broker, Broker.msAuthenticator);
      expect(config.redirectUri, isNull);
      expect(config.prefersEphemeralWebBrowserSession, isFalse);
      expect(config.keychainSharingGroup, isNull);
      expect(config.clientCapabilities, isNull);
    });

    test('equality and hashCode', () {
      // Non-const so identical() does not short-circuit ==.
      AppleConfig make({
        String? authority = 'a',
        AuthorityType authorityType = AuthorityType.b2c,
        Broker broker = Broker.webView,
        String? redirectUri = 'r',
        bool ephemeral = true,
        String? keychain = 'k',
        List<String>? capabilities = const ['ProtApp'],
      }) =>
          AppleConfig(
            authority: authority,
            authorityType: authorityType,
            broker: broker,
            redirectUri: redirectUri,
            prefersEphemeralWebBrowserSession: ephemeral,
            keychainSharingGroup: keychain,
            clientCapabilities: capabilities,
          );
      expectEquality(make(), make(), [
        make(authority: null),
        make(authorityType: AuthorityType.aad),
        make(broker: Broker.safariBrowser),
        make(redirectUri: null),
        make(ephemeral: false),
        make(keychain: null),
        make(capabilities: null),
        make(capabilities: ['other']),
      ]);
    });

    test('enum values', () {
      expect(AuthorityType.values.map((e) => e.name), ['aad', 'b2c']);
      expect(
        Broker.values.map((e) => e.name),
        ['msAuthenticator', 'safariBrowser', 'webView'],
      );
    });
  });

  group('AndroidConfig', () {
    AndroidConfig make({
      String? path = 'assets/msal.json',
      Map<String, dynamic>? config = const {'a': 1},
      String redirectUri = 'msauth://x',
    }) =>
        AndroidConfig(
          configFilePath: path,
          config: config,
          redirectUri: redirectUri,
        );

    test('defaults', () {
      const config = AndroidConfig(redirectUri: 'r');
      expect(config.configFilePath, isNull);
      expect(config.config, isNull);
      expect(config.redirectUri, 'r');
    });

    test('equality and hashCode', () {
      expectEquality(make(), make(config: {'a': 1}), [
        make(path: null),
        make(config: null),
        make(config: {'a': 2}),
        make(redirectUri: 'other'),
      ]);
    });
  });

  group('CustomWebViewConfig', () {
    test('defaults and toJson', () {
      const config = CustomWebViewConfig();
      expect(config.toJson(), {
        'title': null,
        'cancelButtonTitle': 'Cancel',
        'showNavigationControls': false,
      });
    });

    test('toJson with values', () {
      expect(
        const CustomWebViewConfig(
          title: 't',
          cancelButtonTitle: 'Close',
          showNavigationControls: true,
        ).toJson(),
        {
          'title': 't',
          'cancelButtonTitle': 'Close',
          'showNavigationControls': true,
        },
      );
    });

    test('equality and hashCode', () {
      CustomWebViewConfig make({
        String? title = 't',
        String cancel = 'Close',
        bool nav = true,
      }) =>
          CustomWebViewConfig(
            title: title,
            cancelButtonTitle: cancel,
            showNavigationControls: nav,
          );
      expectEquality(make(), make(), [
        make(title: null),
        make(cancel: 'Cancel'),
        make(nav: false),
      ]);
    });
  });

  test('Prompt enum values', () {
    expect(
      Prompt.values.map((e) => e.name),
      ['selectAccount', 'login', 'consent', 'create', 'whenRequired'],
    );
  });
}
