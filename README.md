# MSAL Auth

> ## What changed since 3.5.3
>
> Full details in the [CHANGELOG](CHANGELOG.md).
>
> **3.8.0**
> - iOS/macOS: `signOut` now clears the Microsoft sign-in cookies of the in-app web view, so the user can switch accounts after signing out ([#131](https://github.com/nayanAubie/msal_auth/issues/131)). This covers `Broker.webView` on iOS and every sign-in on macOS. With `Broker.safariBrowser` or `Broker.msAuthenticator`, pass `prompt: Prompt.login` or `Prompt.selectAccount` instead.
> - Android: the build uses built-in Kotlin on AGP 9 and later, which removes the Kotlin Gradle Plugin warning printed since Flutter 3.44.
> - Many native crashes and hangs are fixed. Missing account identifiers, unattached activities, tokens without an expiry date and empty MSAL responses now throw an `MsalException` instead.
> - iOS/macOS: errors are more precise. Real account lookup errors are returned instead of `NO_CURRENT_ACCOUNT`, `MsalUiRequiredException` carries `oauthSubErrorCode`, and `httpStatusCode` is a number.
> - Android: calling a single account method on a multiple account PCA, or the reverse, throws `MsalPcaInitException` instead of never completing.
>
> **3.7.0**
> - New `keychainSharingGroup` in `AppleConfig` keeps the iOS/macOS token cache private to your app.
> - New `forceRefresh` in `acquireTokenSilent` skips the cached access token.
> - **Behaviour change:** a `PCA_INIT` failure throws `MsalPcaInitException` instead of `MsalException`.
> - **Behaviour change:** `MsalUser.toJson` writes the same keys that `fromJson` reads.
> - Errors with missing fields, and unmapped MSAL error codes, reach Dart as an `MsalException` instead of a `TypeError` or a crash.
>
> **3.6.0**
> - **Minimum platform change:** iOS 17.0 and macOS 14.0, required by native MSAL 2.15.0 and later.
> - **Behaviour change (iOS/macOS):** the web browser session is no longer forced to be ephemeral. Pass `prefersEphemeralWebBrowserSession: true` in `AppleConfig` to keep the old behaviour.
> - Native MSAL pinned to Android `8.7.1` and iOS/macOS `2.19.2`.
> - Android: the JSON config file is optional. Configure MSAL from Dart with `AndroidConfig.config`. `account_mode` is set by the plugin.
> - Config, account and result classes have `==`, `hashCode` and `const` constructors.

Microsoft Authentication 🔐 Library for Flutter.

`msal_auth` plugin provides Microsoft authentication in Android and iOS devices using native MSAL library. This is very straightforward and easy to use.

## Platform Support

| Android |
| ------- |
| SDK 21+ |

### CocoaPods

| iOS | macOS  |
| --- | ------ |
| 17+ | 14+    |

### Swift Package Manager (SPM)

| iOS | macOS |
| --- | ----- |
| 17+ | 14+   |

> **Note** The minimum `iOS` and `macOS` versions may differ between CocoaPods and Swift Package Manager (SPM), as these requirements are determined by the [MSAL native Swift library] and are not requirements of this Flutter plugin.

## Features 🚀

- Option to set one of the following broker (Authentication middleware):
  - MS Authenticator App
  - Browser
  - In-App WebView
- **Single** & **Multiple** account mode support
- Supports different identity providers (authority):
  - **AAD** (Microsoft Entra ID)
  - **B2C** (Business to customer)
- Acquire token **interactively** & **silently**
- Option to set **login hint** & **prompt type** in acquiring token
- Complete authentication result with account information
- Check **shared device mode** status
---

To implement `MSAL` in Flutter, you first need to set up an app in the `Azure Portal` and configure certain platform-specific settings.

➡ Follow the step-by-step guide below ⬇️

## Create an App in Azure Portal

- First, sign up and create an app on the [Azure Portal].
- To create the app, search for `App registrations`, click on it, and navigate to `New registration`.
- Fill in the `Name` field, select the `Supported account types`, and register the app.
- Once the application is created, you will see the `Application (client) ID` and `Directory (tenant) ID`. These values are required in your Dart code.

  ![Azure Dashboard](/Screenshots/Azure-Dashboard.png)

- Next, you need to add platform-specific configurations for **Android** and **iOS/macOS** in the Azure Portal. To do this, navigate to `Manage > Authentication > Add platform`.

---

### Android Setup - Azure portal

For Android, You need to provide `package name` and `signature hash`. To generate a signature hash in Flutter, use the below command from your project's `android` folder:

- Debug:
  ```Bash
  keytool -exportcert -alias androiddebugkey -keystore ~/.android/debug.keystore -storepass android -keypass android | openssl sha1 -binary | openssl base64
  ```

- Release:
  ```Bash
  keytool -exportcert -alias upload -keystore app/upload-keystore.jks | openssl sha1 -binary | openssl base64
  ```

  - Ensure you have `upload-keystore.jks` file placed inside `android/app` folder. Follow the Flutter's documentation [Build and release an Android app] to create a release setup.

Register both signature hash in Azure's Android Platform configurations.

---
  
### iOS/macOS Setup - Azure portal

- You need to provide only `Bundle ID` of your iOS/macOS app. `Redirect URI` will be generated automatically by system.

  ![iOS Redirect URI](/Screenshots/iOS-Redirect-URI.png)

That's it for the Azure portal configuration.

---

Please follow the platform configuration ⬇️ before jump to the `Dart` code.

## Android Configuration

This plugin offers full customization, allowing you to provide a configuration `JSON` file to be used during application creation & authentication.

Follow the steps below to complete the Android configuration.

### Creating MSAL Configuration JSON

- Create an `msal_config.json` file in the `/assets` folder of your project and copy the **JSON** content from the [Microsoft default configuration file].
- Obtain the `redirect_uri` from the **Azure Portal**. This URI is required in the Android configuration when creating the public client application using Dart code.
- The redirect URI typically follows this format for Android:

  ```
  msauth://<APP_PACKAGE_NAME>/<BASE64_ENCODED_PACKAGE_SIGNATURE>
  ```

- Android redirect URI from Azure Portal:

  ![Android Redirect URI](/Screenshots/Azure-Android-Redirect-URI.png)

> There is no need to include `client_id`, `redirect_uri` and `account_mode` in this JSON, as they will be added programmatically by the Dart code when the public client application is created.

---

### Configuring in Dart instead of a JSON file

The JSON file is optional. Leave out `configFilePath` to use the native MSAL defaults, and pass any setting you need through `config`, using the same keys as the JSON file:

```Dart
AndroidConfig(
  redirectUri: '<Android Redirect URI>',
  config: {
    'authorization_user_agent': 'BROWSER',
  },
)
```

When both are given, top-level keys in `config` override the ones from the file.

---

### Setup Account Mode

`account_mode` is set by the plugin: `SINGLE` for `SingleAccountPca` and `MULTIPLE` for `MultipleAccountPca`. A value in the configuration file or in `config` is ignored.

---

### Setup Authority

Follow the [Android MSAL Authority] documentation to configure it in various ways, depending on your application's requirements.

---

### Setup Broker (Authentication Middleware) (Optional)

- **Set broker authentication** (authenticate user by [Microsoft Authenticator App])

  ```JSON
  "broker_redirect_uri_registered": true
  ```

  - If the Authenticator app is not installed on the Android device, the `authorization_user_agent` configuration will be used for authentication.

- **Authenticate using Browser**

  ```JSON
  "broker_redirect_uri_registered": false,
  "authorization_user_agent": "BROWSER"
  ```

- **Authenticate using WebView**

  ```JSON
  "broker_redirect_uri_registered": false,
  "authorization_user_agent": "WEBVIEW"
  ```

---

### Add Internet and Network State permission in AndroidManifest.xml

This permission declaration is required for browser-delegated authentication:

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
```

---

### Add BrowserTabActivity in AndroidManifest.xml

If you use `Browser` or `Authenticator` app for authentication, you must specify `BrowserTabActivity` within the `<application>` tag in your **AndroidManifest.xml** file.

```XML
<application>
...

  <activity android:name="com.microsoft.identity.client.BrowserTabActivity">
      <intent-filter>
          <action android:name="android.intent.action.VIEW" />

          <category android:name="android.intent.category.DEFAULT" />
          <category android:name="android.intent.category.BROWSABLE" />

          <data
              android:host="com.example.msal_auth_example"
              android:path="/<BASE64_ENCODED_PACKAGE_SIGNATURE>"
              android:scheme="msauth" />
      </intent-filter>
  </activity>
    
</application>
```
- Replace `host` with your app's package name and `path` with the `base64 signature hash` that was generated earlier.
- To load debug and release signature hash programmatically in your project, follow the [`example README`] and [`example`] code.

> To learn more about configuring JSON, follow [Android MSAL configuration].

### ProGuard

You don't need to include any rules for `MSAL Android` library as this is done using [`consumer-rules.pro`] file within this Flutter plugin.

> For more info regarding ProGuard, follow [Android App Optimization].

## iOS Configuration

- Add a new keychain group `com.microsoft.adalcache` to your project capabilities.

  ![iOS Keychain Sharing](/Screenshots/iOS-Keychain-Sharing.png)

> Without this configuration, your app will not be able to open the [Microsoft Authenticator] app if specified in the broker. Additionally, the `logout` method will throw an exception because it will not be able to find the account in the cache.

> Every app of the same Apple team that uses this default group shares one token cache. Apps with the same client ID then see each other's accounts, and `signOut()` in one app signs the user out of the others. To keep the cache private to your app, add your own keychain group (e.g. your bundle identifier) instead and pass it as `keychainSharingGroup` in `AppleConfig`. The same applies to macOS.

---

### `Info.plist` Modification

- Add your application's redirect URI scheme to your `Info.plist` file:

  ```plist
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>msauth.$(PRODUCT_BUNDLE_IDENTIFIER)</string>
        </array>
    </dict>
  </array>
  ```

- Add `LSApplicationQueriesSchemes` to use the [Microsoft Authenticator] app as a broker for authentication. Not required when `Safari Browser` or `WebView` is used as a broker.

  ```plist
  <key>LSApplicationQueriesSchemes</key>
  <array>
	  <string>msauthv2</string>
	  <string>msauthv3</string>
  </array>
  ```

  - If you use `Broker.msAuthenticator` after declaring the above schemes but the Authenticator app is not installed on the iPhone, the authentication will fall back to using `Safari Browser`.

---

### Handle `callback` from MSAL

> Applicable only when using version `3.3.0` or earlier. Starting from version `3.4.0`, callback handling is managed internally by the plugin, so no additional setup is required on the app side.

- Your app needs to handle login success callback if app uses [Microsoft Authenticator] app OR `Safari Browser` for authentication. `WebView` does not require it.
- Your app needs to handle the **login success callback** if it uses the [Microsoft Authenticator] app or `Safari Browser` for authentication. `WebView` does not require this callback.

#### AppDelegate.swift

```swift
import MSAL

override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
      return MSALPublicClientApplication.handleMSALResponse(url, sourceApplication: options[UIApplication.OpenURLOptionsKey.sourceApplication] as? String)
}
```

- Refer to the [`AppDelegate.swift`] file in the example app for more clarity.

- If you adopted `UISceneDelegate` on iOS 13+, MSAL callback needs to be placed into the appropriate delegate method of `UISceneDelegate` instead of `AppDelegate`.

#### SceneDelegate.swift

```swift
import MSAL

func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        
  guard let urlContext = URLContexts.first else {
    return
  }
        
  let url = urlContext.url
  let sourceApp = urlContext.options.sourceApplication
        
  MSALPublicClientApplication.handleMSALResponse(url, sourceApplication: sourceApp)
}
```

> See more info on [iOS MSAL configuration].

## macOS Configuration

- Add a new keychain group `com.microsoft.identity.universalstorage` to your project capabilities.
  
  ![macOS Keychain Sharing](/Screenshots/macOS-Keychain-Sharing.png)

- If you encounter the `NSPOSIXErrorDomain` error while using `acquireToken` in a macOS debug app, it indicates a missing network entitlement required for the app in debug mode. To fix this issue, add the following configuration to the [`DebugProfile.entitlements`] file:

  ```xml
  <key>com.apple.security.network.client</key>
  <true/>
  ```

## Code Implementation 👨‍💻

This section covers how to write the `Dart` code to set up an `MSAL` application in `Flutter` and authenticate the user.

### Create Public Client Application

Create the public client app based on your account mode. usually, it is a single account mode.

```Dart
final msalAuth = await SingleAccountPca.create(
  clientId: '<MICROSOFT_CLIENT_ID>',
  androidConfig: AndroidConfig(
    configFilePath: 'assets/msal_config.json',
    redirectUri: '<Android Redirect URI>',
  ),
  appleConfig: AppleConfig(
    authority: '<Optional, but must be provided for b2c>',
    // Change authority type to 'b2c' for business to customer flow.
    authorityType: AuthorityType.aad,
    // Change broker if you need. Applicable to both iOS and macOS.
    // Setting it to 'Broker.webView' / 'Broker.safariBrowser' disables the
    // Microsoft SSO extension and uses the web view instead — useful on
    // managed Macs where the broker cannot resolve the app's Team ID.
    broker: Broker.msAuthenticator,
    // Optional. Explicit redirect URI (e.g. 'msauth.<team-id>.<bundle-id>://auth').
    // When set, MSAL uses it directly instead of deriving the default redirect
    // and resolving the Apple Team ID via keychain — which fails on some managed
    // devices with "teamId is missing". Omit to keep the default behavior.
    redirectUri: '<Optional Apple Redirect URI>',
    // Optional, defaults to 'false' (same as native MSAL). Set to 'true' for a
    // private 'ASWebAuthenticationSession' that does not share Safari cookies.
    prefersEphemeralWebBrowserSession: false,
    // Optional. Keychain group of the token cache (without the Team ID prefix).
    // Omit to use the MSAL default group, which all apps of your Apple team share.
    keychainSharingGroup: '<Optional keychain group>',
  ),
);
```

- By default, login will be attempted to AAD (Microsoft Entra ID). if you want to use B2C, set the `authorityType` to `AuthorityType.b2c`.

- To modify value of `authority` in `iOS/macOS`, follow [Configure iOS/macOS authority].

- `prefersEphemeralWebBrowserSession` only affects the system web authentication session (`ASWebAuthenticationSession`), used by `Broker.msAuthenticator` when the Authenticator app does not handle the request, and by `Broker.safariBrowser` on macOS.
  - `false` (default, same as native MSAL): the session shares cookies with Safari, so users already signed in to Microsoft are not asked to sign in again. iOS shows the system "<App> Wants to Use 'microsoftonline.com' to Sign In" prompt, and the Microsoft Enterprise SSO plug-in (Intune / Company Portal) can take part in the request, which device-based Conditional Access needs.
  - `true`: private session. No Safari cookies, no system prompt, and the user signs in every time.
  - **Behaviour change in 3.6.0:** earlier versions always forced `true`. Pass `prefersEphemeralWebBrowserSession: true` to keep the old behaviour.

- On `iOS`, if the broker is set to `AuthMiddleware.msAuthenticator` and the `Authenticator` app is not installed on the device, it will fall back to using `Safari Browser` for authentication.

---

### Acquire Token (Login to Microsoft Account)

This method opens the **Microsoft login page** in the specified broker and provides the **authentication result** upon a successful login. The result includes the `accessToken`.

```Dart
final authResult = await publicClientApplication.acquireToken(
  scopes: <String>[
    'https://graph.microsoft.com/user.read',
    // Add other scopes here if required.
  ],
  // UI option for authentication, default is [Prompt.whenRequired]
  prompt: Prompt.login,
  // Provide 'loginHint' if you have.
  loginHint: '<Email Id / Username / Unique Identifier>',
  // Optional: Custom authority URL for B2C or different
  // tenant scenarios
  authority: '<Authority URL>',
);

log('Auth result: ${authResult.toJson()}');
```

---

### Acquire Token by Silent Call 🔇

Typically, this method should be called when the `accessToken` expires. It uses the refresh token from the cached account, performs authentication in the background, and returns the authentication result, similar to the `acquireToken()` method.

The app can store the `expiresOn` value of the `AuthenticationResult` in the preferences and check the following condition before using the `accessToken`:

> **Warning:** never trust the device clock when you check `expiresOn` or a token's time claims (`exp`, `iat`, `nbf`). Device clocks drift and users can change them, so `DateTime.now()` can treat a valid token as expired, or an expired one as valid. Compare against a time synced with an NTP server instead, for example `NTP.now()` from the [`ntp`] package, or a time returned by your own server. MSAL's own cache check in `acquireTokenSilent` also relies on the device clock. If an API rejects a token as expired, call `acquireTokenSilent` with `forceRefresh: true`.

```Dart
// Time synced with an NTP server, not the device clock.
final now = await NTP.now();
if (expiresOn.isBefore(now)) {
  final authResult = await publicClientApplication.acquireTokenSilent(
    scopes: <String>[], // List of string same as "acquireToken()"
    identifier: 'Account Identifier, required for multiple account mode',
    // Authority URL where you want to refresh tokens using
    // a different policy than the original authentication.
    // Required for B2C scenarios.
    authority: '<Authority URL>',
    // Optional. Set to true to skip the cached access token, e.g. when an API
    // rejects a token that has not expired yet.
    forceRefresh: false,
  );

  log('Auth result: ${authResult.toJson()}');
  // Store new value of "expiresOn" or entire "authResult" object.
}
```

> This method can throw an `MsalUiRequiredException` if the refresh token has expired or does not exist. In this case, the `acquireToken()` method should typically be called to prompt the user for interactive authentication and obtain a new access token.

```Dart
try {
  acquireTokenSilent();
} on MsalException catch (e) {
  if (e is MsalUiRequiredException) {
    await acquireToken();
    // Handle auth result
  }
}
```

All other types of exceptions are optional to handle, depending on your use case.

---

### Shared Device Mode Status

Indicates whether the device is configured by the administrator in Shared Device Mode. When enabled, the device is intended for use by multiple employees. Users can sign in to access work resources, and once they sign out after completing their shift or task, the device is immediately ready for the next employee.

```Dart
Future<bool?> isSharedDevice() async {
  try {
    final isSharedDevice = await publicClientApplication?.isSharedDevice();
    return isSharedDevice;
  } on MsalException catch (e) {
    return false;
  }
}
```

---

### Exception Handling 🚨

All MSAL exceptions thrown by the Android and iOS/macOS platforms can be handled on the Dart side. You can manage them according to your use case, such as by logging the errors, displaying user-friendly messages, retrying the operation, or triggering specific app behaviors based on the type of exception.

You can learn more about [MSAL exceptions - Android] and [MSAL exceptions - iOS/macOS].

---

### Setup Example App 📱

The [`example`] app demonstrates all the features supported by this plugin with providing a practical implementation.

See the [`example README`] for detailed setup instructions.


[Azure Portal]: https://portal.azure.com/
[`ntp`]: https://pub.dev/packages/ntp
[Build and release an Android app]: https://docs.flutter.dev/deployment/android
[Android App Optimization]: https://developer.android.com/topic/performance/app-optimization/enable-app-optimization
[Microsoft default configuration file]: https://learn.microsoft.com/en-in/entra/identity-platform/msal-configuration#the-default-msal-configuration-file
[Microsoft Authenticator App]: https://play.google.com/store/apps/details?id=com.azure.authenticator
[Android MSAL configuration]: https://learn.microsoft.com/en-in/entra/identity-platform/msal-configuration
[Android MSAL Authority]: https://learn.microsoft.com/en-us/entra/identity-platform/msal-configuration#authorities
[iOS MSAL configuration]: https://learn.microsoft.com/en-us/entra/msal/objc/install-and-configure-msal#configuring-your-project-to-use-msal
[Microsoft Authenticator]: https://apps.apple.com/us/app/microsoft-authenticator/id983156458
[Configure iOS/macOS authority]: https://learn.microsoft.com/en-us/entra/msal/objc/configure-authority#change-the-default-authority
[MSAL exceptions - Android]: https://learn.microsoft.com/en-us/entra/identity-platform/msal-android-handling-exceptions
[MSAL exceptions - iOS/macOS]: https://learn.microsoft.com/en-us/entra/msal/objc/error-handling-ios
[MSAL native Swift library]: https://github.com/AzureAD/microsoft-authentication-library-for-objc
[`example`]: example
[`example README`]: example/README.md
[`consumer-rules.pro`]: android/consumer-rules.pro
[`AppDelegate.swift`]: example/ios/Runner/AppDelegate.swift
[`DebugProfile.entitlements`]: example/macos/Runner/DebugProfile.entitlements