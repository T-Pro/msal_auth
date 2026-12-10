import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:msal_auth/msal_auth.dart';
import 'package:msal_auth/src/utils/utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final json = <String, dynamic>{
    'accessToken': 'token',
    'authenticationScheme': 'Bearer',
    'expiresOn': 1000,
    'idToken': null,
    'authority': 'https://login.microsoftonline.com/common',
    'tenantId': null,
    'scopes': ['user.read'],
    'correlationId': null,
    'account': <Object?, Object?>{'id': '1', 'username': 'u', 'name': 'n'},
  };

  test('results with the same values are equal', () {
    final a = AuthenticationResult.fromJson(json);
    final b = AuthenticationResult.fromJson(json);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(
      a,
      isNot(
        AuthenticationResult.fromJson({...json, 'scopes': const <String>[]}),
      ),
    );
  });

  test('platform maps are decoded without manual casts', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('msal_auth'),
      (call) async => call.method == 'acquireTokenSilent' ? json : null,
    );

    final result = await PublicClientApplication()
        .acquireTokenSilent(scopes: ['user.read']);

    expect(result, AuthenticationResult.fromJson(json));
  });

  test('android config can be built without a JSON asset', () async {
    final config = await Utils.createAndroidConfig(
      clientId: 'client',
      singleAccount: true,
      androidConfig: const AndroidConfig(
        redirectUri: 'msauth://app/hash',
        config: {'account_mode': 'MULTIPLE', 'authorization_user_agent': 'X'},
      ),
    );

    expect(config, {
      'authorization_user_agent': 'X',
      'client_id': 'client',
      'redirect_uri': 'msauth://app/hash',
      'account_mode': 'SINGLE',
    });
  });
}
