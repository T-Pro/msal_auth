import 'package:flutter/foundation.dart';

/// Configuration class for iOS & MacOS platform.
@immutable
final class AppleConfig {
  /// Required when using B2C authority.
  /// For more information, follow:
  /// https://learn.microsoft.com/en-us/entra/msal/objc/configure-authority#b2c
  final String? authority;

  /// Type of authority to authenticate against.
  final AuthorityType authorityType;

  /// Authentication middleware that is used to perform authentication.
  /// Used on both iOS and macOS. Disabling the broker (`webView` /
  /// `safariBrowser`) routes auth through the web view instead of the
  /// Microsoft SSO extension, which is required on managed Macs where the
  /// broker cannot resolve the app's Team ID.
  final Broker broker;

  /// Redirect URI registered for this app in the Azure portal
  /// (Authentication → Mobile and desktop, e.g.
  /// `msauth.<team-id>.<bundle-id>://auth`). When provided, MSAL uses this
  /// URI directly instead of deriving the default `msauth.<bundle-id>`
  /// redirect and resolving the Apple Team ID via keychain — which fails on
  /// some managed devices with "teamId is missing". Optional; when null,
  /// upstream default-derivation behavior is preserved.
  final String? redirectUri;

  /// Whether the system web authentication session
  /// (`ASWebAuthenticationSession`) should be private (ephemeral).
  ///
  /// When `false` (default, same as native MSAL), the session shares cookies
  /// with Safari, so users already signed in to Microsoft get SSO, the system
  /// shows the `"<App>" Wants to Use "microsoftonline.com" to Sign In` prompt,
  /// and the Microsoft Enterprise SSO plug-in can take part in the request
  /// (needed for device-based Conditional Access).
  ///
  /// When `true`, no cookies or browsing data are shared with Safari, the
  /// system prompt is not shown, and the user must sign in every time.
  ///
  /// Only affects `ASWebAuthenticationSession`, i.e. it has no effect on
  /// [Broker.webView], on iOS [Broker.safariBrowser], or when the request is
  /// handled by the Microsoft Authenticator app.
  final bool prefersEphemeralWebBrowserSession;

  /// Keychain group in which MSAL stores the token cache, without the Team ID
  /// prefix. MSAL defaults to `com.microsoft.adalcache` on iOS and
  /// `com.microsoft.identity.universalstorage` on macOS, which every app of the
  /// same Apple team shares: apps using the same client ID then see each
  /// other's accounts, and signing out in one app signs out the others. Set a
  /// group that only your app declares in its entitlements (e.g. the bundle
  /// identifier) to keep its cache private. Optional; when null, the MSAL
  /// default is used.
  final String? keychainSharingGroup;

  /// Client capabilities sent to Microsoft Entra ID, set on MSAL's
  /// `clientApplicationCapabilities`. For example `['ProtApp']` tells Entra
  /// the app supports Intune app protection, so a Conditional Access policy
  /// that requires it returns `MsalProtectionPolicyRequiredException` instead
  /// of blocking the sign-in. Optional; when null, MSAL sends none.
  final List<String>? clientCapabilities;

  const AppleConfig({
    this.authority,
    this.authorityType = AuthorityType.aad,
    this.broker = Broker.msAuthenticator,
    this.redirectUri,
    this.prefersEphemeralWebBrowserSession = false,
    this.keychainSharingGroup,
    this.clientCapabilities,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppleConfig &&
          other.authority == authority &&
          other.authorityType == authorityType &&
          other.broker == broker &&
          other.redirectUri == redirectUri &&
          other.prefersEphemeralWebBrowserSession ==
              prefersEphemeralWebBrowserSession &&
          other.keychainSharingGroup == keychainSharingGroup &&
          listEquals(other.clientCapabilities, clientCapabilities);

  @override
  int get hashCode => Object.hash(
        authority,
        authorityType,
        broker,
        redirectUri,
        prefersEphemeralWebBrowserSession,
        keychainSharingGroup,
        clientCapabilities == null ? null : Object.hashAll(clientCapabilities!),
      );
}

/// Type of authority to authenticate against.
enum AuthorityType {
  /// Microsoft Entra ID (formerly Azure Active Directory).
  aad,

  /// Business-to-Consumer.
  b2c
}

/// Types of broker that is used while authenticating user.
enum Broker {
  /// MS Authenticator app will be used if installed on a device, otherwise
  /// Safari browser will be used.
  msAuthenticator,

  /// Safari browser will be used.
  safariBrowser,

  /// WebView will be used.
  webView
}
