import Flutter
import MSAL

/// Singleton class that manages required objects for [MsalAuthPlugin].
class MsalAuth {
    static var pcaType : PublicClientApplicationType!
    static var authorityType : AuthorityType!
    static var publicClientApplication : MSALPublicClientApplication!
    static var prefersEphemeralWebBrowserSession = false
    static var broker = Broker.msAuthenticator
}

/// Public client application type.
enum PublicClientApplicationType {
    case single
    case multiple
}

/// Broker used for authentication. Raw values match the Dart `Broker` enum names.
enum Broker: String {
    case msAuthenticator
    case safariBrowser
    case webView
}

/// Authority type.
enum AuthorityType {
    case aad
    case b2c
}
