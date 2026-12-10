import Flutter
import MSAL
import WebKit
import UIKit
import XCTest

@testable import msal_auth

/// Unit tests for the iOS layer of the plugin. They drive `MsalAuthPlugin.handle`
/// the way the method channel does, with no network and no interactive login.
class RunnerTests: XCTestCase {

  private let clientId = "00000000-0000-0000-0000-000000000000"
  private let aadAuthority = "https://login.microsoftonline.com/common"
  private let b2cAuthority =
    "https://contoso.b2clogin.com/tfp/contoso.onmicrosoft.com/B2C_1_signin"

  private var plugin: MsalAuthPlugin!

  override func setUp() {
    super.setUp()
    plugin = MsalAuthPlugin()
    // MsalAuth is a process-wide singleton: start every test without a PCA.
    MsalAuth.publicClientApplication = nil
    MsalAuth.pcaType = nil
    MsalAuth.authorityType = nil
    MsalAuth.broker = .msAuthenticator
    MsalAuth.prefersEphemeralWebBrowserSession = false
  }

  // MARK: - Helpers

  /// Calls `handle` and returns what was passed to the result callback,
  /// failing unless the callback runs exactly once.
  @discardableResult
  private func invoke(
    _ method: String, _ arguments: Any? = nil,
    file: StaticString = #filePath, line: UInt = #line
  ) -> Any? {
    let done = expectation(description: "\(method) result")
    var calls = 0
    var value: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: arguments)) {
      calls += 1
      value = $0
      done.fulfill()
    }
    wait(for: [done], timeout: 10)
    // Give a late second call a chance to show up.
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    XCTAssertEqual(calls, 1, "\(method) result callback count", file: file, line: line)
    return value
  }

  private func assertError(
    _ value: Any?, code: String, messageContains: String? = nil,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    guard let error = value as? FlutterError else {
      return XCTFail("expected FlutterError \(code), got \(String(describing: value))",
        file: file, line: line)
    }
    XCTAssertEqual(error.code, code, error.message ?? "", file: file, line: line)
    if let messageContains {
      XCTAssertTrue(
        error.message?.contains(messageContains) == true,
        "message \(String(describing: error.message)) lacks \(messageContains)",
        file: file, line: line)
    }
  }

  private func pcaArgs(_ extra: [String: Any] = [:]) -> [String: Any] {
    var args: [String: Any] = [
      "clientId": clientId,
      "authority": NSNull(),
      "authorityType": "aad",
      "redirectUri": NSNull(),
      "keychainSharingGroup": NSNull(),
      "broker": "msAuthenticator",
      "prefersEphemeralWebBrowserSession": false,
    ]
    extra.forEach { args[$0] = $1 }
    return args
  }

  private func createPca(
    _ method: String = "createSingleAccountPca", _ extra: [String: Any] = [:],
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let value = invoke(method, pcaArgs(extra), file: file, line: line)
    XCTAssertEqual(value as? Bool, true, "\(String(describing: value))", file: file, line: line)
  }

  /// MSAL marks these initialisers unavailable; build instances through
  /// NSObject's init and fill the backing properties with KVC.
  private func make<T: NSObject>(_ type: T.Type, _ values: [String: Any]) -> T {
    let object = (type as NSObject.Type).init() as! T
    values.forEach { object.setValue($1, forKey: $0) }
    return object
  }

  private func msalError(_ code: MSALError, _ userInfo: [String: Any] = [:]) -> NSError {
    NSError(domain: MSALErrorDomain, code: code.rawValue, userInfo: userInfo)
  }

  private func mapError(_ error: NSError) -> FlutterError {
    var value: Any?
    var calls = 0
    plugin.setMsalError(error: error) {
      calls += 1
      value = $0
    }
    XCTAssertEqual(calls, 1)
    return value as! FlutterError
  }

  // MARK: - Dispatch and argument validation

  func testUnknownMethodIsNotImplemented() {
    let value = invoke("getPlatformVersion")
    XCTAssertTrue((value as AnyObject) === (FlutterMethodNotImplemented as AnyObject))
  }

  func testCreatePcaRejectsInvalidArguments() {
    for method in ["createSingleAccountPca", "createMultipleAccountPca"] {
      let invalid: [Any?] = [
        nil,
        "not a map",
        pcaArgs(["clientId": NSNull()]),
        pcaArgs(["clientId": 42]),
        pcaArgs(["broker": NSNull()]),
        pcaArgs(["broker": "unknownBroker"]),
      ]
      for args in invalid {
        assertError(invoke(method, args), code: "INVALID_DATA", messageContains: method)
      }
    }
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testAcquireTokenRejectsInvalidArguments() {
    let invalid: [Any?] = [
      nil,
      ["prompt": "login"],
      ["scopes": "openid", "prompt": "login"],
      ["scopes": ["openid"]],
      ["scopes": ["openid"], "prompt": NSNull()],
    ]
    for args in invalid {
      assertError(invoke("acquireToken", args), code: "INVALID_DATA", messageContains: "acquireToken")
    }
  }

  func testAcquireTokenSilentRejectsInvalidArguments() {
    for args: Any? in [nil, ["identifier": "id"], ["scopes": NSNull()]] {
      assertError(
        invoke("acquireTokenSilent", args), code: "INVALID_DATA",
        messageContains: "acquireTokenSilent")
    }
  }

  func testAccountMethodsRequireStringIdentifier() {
    for method in ["getAccount", "removeAccount"] {
      for args: Any? in [nil, 42, ["identifier": "id"]] {
        assertError(invoke(method, args), code: "INVALID_DATA", messageContains: method)
      }
    }
  }

  // MARK: - Calls before a PCA exists

  func testCallsBeforePcaCreationReturnPcaInit() {
    let calls: [(String, Any?, String)] = [
      ("acquireToken", ["scopes": ["openid"], "prompt": "login"], "acquireToken"),
      ("acquireTokenSilent", ["scopes": ["openid"]], "acquireTokenSilent"),
      ("currentAccount", nil, "getCurrentAccount"),
      ("signOut", nil, "signOut"),
      ("getAccount", "some-id", "getAccount"),
      ("getAccounts", nil, "getAccounts"),
      ("isSharedDevice", nil, "isSharedDevice"),
      ("removeAccount", "some-id", "removeAccount"),
    ]
    for (method, args, name) in calls {
      assertError(invoke(method, args), code: "PCA_INIT", messageContains: name)
    }
  }

  // MARK: - PCA creation and argument parsing

  func testCreateSingleAccountPca() {
    createPca()
    XCTAssertNotNil(MsalAuth.publicClientApplication)
    XCTAssertEqual(MsalAuth.pcaType, .single)
    XCTAssertEqual(MsalAuth.authorityType, .aad)
    XCTAssertEqual(MsalAuth.publicClientApplication.configuration.clientId, clientId)
  }

  func testCreateMultipleAccountPca() {
    createPca("createMultipleAccountPca")
    XCTAssertEqual(MsalAuth.pcaType, .multiple)
  }

  func testCreatePcaWithOnlyRequiredArguments() {
    let value = invoke("createSingleAccountPca", ["clientId": clientId, "broker": "webView"])
    XCTAssertEqual(value as? Bool, true)
    XCTAssertEqual(MsalAuth.authorityType, .aad)
    XCTAssertFalse(MsalAuth.prefersEphemeralWebBrowserSession)
  }

  func testBrokerParsingSetsBrokerAvailability() {
    let cases: [(String, Broker, MSALBrokeredAvailability)] = [
      ("msAuthenticator", .msAuthenticator, .auto),
      ("safariBrowser", .safariBrowser, .none),
      ("webView", .webView, .none),
    ]
    for (name, broker, availability) in cases {
      createPca("createSingleAccountPca", ["broker": name])
      XCTAssertEqual(MsalAuth.broker, broker, name)
      XCTAssertEqual(MSALGlobalConfig.brokerAvailability, availability, name)
    }
  }

  func testAuthorityTypeParsing() {
    for (name, expected) in [("aad", AuthorityType.aad), ("b2c", .b2c), ("other", .aad)] {
      createPca("createSingleAccountPca", ["authorityType": name])
      XCTAssertEqual(MsalAuth.authorityType, expected, name)
    }
  }

  func testPrefersEphemeralWebBrowserSessionParsing() {
    createPca("createSingleAccountPca", ["prefersEphemeralWebBrowserSession": true])
    XCTAssertTrue(MsalAuth.prefersEphemeralWebBrowserSession)
    createPca("createSingleAccountPca", ["prefersEphemeralWebBrowserSession": NSNull()])
    XCTAssertFalse(MsalAuth.prefersEphemeralWebBrowserSession)
  }

  func testRedirectUriIsPassedToConfig() {
    let redirect = "msauth.com.example.msalAuthExample://auth"
    createPca("createSingleAccountPca", ["redirectUri": redirect])
    XCTAssertEqual(MsalAuth.publicClientApplication.configuration.redirectUri, redirect)
  }

  func testKeychainSharingGroupIsPassedToConfig() {
    createPca("createSingleAccountPca", ["keychainSharingGroup": "com.example.shared"])
    XCTAssertEqual(
      MsalAuth.publicClientApplication.configuration.cacheConfig.keychainSharingGroup,
      "com.example.shared")
  }

  func testKeychainSharingGroupDefaultsToMsalGroupWhenNull() {
    createPca()
    XCTAssertEqual(
      MsalAuth.publicClientApplication.configuration.cacheConfig.keychainSharingGroup,
      MSALCacheConfig.defaultKeychainSharingGroup())
  }

  func testAadAuthorityIsUsed() {
    createPca("createSingleAccountPca", ["authority": aadAuthority])
    let authority = MsalAuth.publicClientApplication.configuration.authority
    XCTAssertTrue(authority is MSALAADAuthority)
    XCTAssertEqual(authority.url.absoluteString, aadAuthority)
  }

  func testB2cAuthorityIsUsedAndKnown() {
    createPca("createSingleAccountPca", ["authority": b2cAuthority, "authorityType": "b2c"])
    let config = MsalAuth.publicClientApplication.configuration
    XCTAssertTrue(config.authority is MSALB2CAuthority)
    XCTAssertEqual(config.authority.url.absoluteString, b2cAuthority)
    XCTAssertEqual(config.knownAuthorities.map { $0.url.absoluteString }, [b2cAuthority])
  }

  func testUnparsableAuthorityReturnsInvalidAuthority() {
    assertError(
      invoke("createSingleAccountPca", pcaArgs(["authority": ""])),
      code: "INVALID_AUTHORITY")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testAuthorityRejectedByMsalIsMappedToFlutterError() {
    // A non-https authority fails MSALAuthority init with an MSAL error.
    let value = invoke("createSingleAccountPca", pcaArgs(["authority": "http://example.com/common"]))
    let error = value as? FlutterError
    XCTAssertNotNil(error, "\(String(describing: value))")
    XCTAssertEqual(error?.code, "INTERNAL_ERROR", error?.message ?? "")
    XCTAssertEqual(
      (error?.details as? [String: Any])?["internalErrorCode"] as? Int,
      MSALInternalError.internalErrorUnexpected.rawValue,
      "\(String(describing: error?.details))")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testB2cAuthorityMustBeHttps() {
    // MSALB2CAuthority itself accepts http, so the plugin rejects it.
    assertError(
      invoke(
        "createSingleAccountPca",
        pcaArgs(["authority": "http://contoso.b2clogin.com/tfp/x/y", "authorityType": "b2c"])),
      code: "INVALID_AUTHORITY")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testFailedCreateKeepsPreviousSettings() {
    createPca(
      "createSingleAccountPca",
      ["broker": "webView", "authorityType": "aad", "prefersEphemeralWebBrowserSession": false])
    let pca = MsalAuth.publicClientApplication
    assertError(
      invoke(
        "createMultipleAccountPca",
        pcaArgs([
          "authority": "", "broker": "safariBrowser", "authorityType": "b2c",
          "prefersEphemeralWebBrowserSession": true,
        ])),
      code: "INVALID_AUTHORITY")
    XCTAssertTrue(MsalAuth.publicClientApplication === pca)
    XCTAssertEqual(MsalAuth.pcaType, .single)
    XCTAssertEqual(MsalAuth.broker, .webView)
    XCTAssertEqual(MsalAuth.authorityType, .aad)
    XCTAssertFalse(MsalAuth.prefersEphemeralWebBrowserSession)
    XCTAssertEqual(MSALGlobalConfig.brokerAvailability, .none)
    // A failure later in creation (PCA_INIT) must restore it as well.
    createPca("createSingleAccountPca", ["broker": "msAuthenticator"])
    assertError(
      invoke("createSingleAccountPca", pcaArgs(["clientId": "", "broker": "webView"])),
      code: "PCA_INIT")
    XCTAssertEqual(MSALGlobalConfig.brokerAvailability, .auto)
  }

  func testInvalidClientIdReturnsPcaInit() {
    // An empty client id is rejected by MSALPublicClientApplication init.
    let value = invoke("createSingleAccountPca", pcaArgs(["clientId": ""]))
    assertError(value, code: "PCA_INIT", messageContains: "Unable to create public client application")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  // MARK: - Calls with a PCA and an empty cache

  func testCurrentAccountWithoutSignedInUser() {
    createPca()
    assertError(invoke("currentAccount"), code: "NO_CURRENT_ACCOUNT")
  }

  func testSignOutWithoutSignedInUser() {
    createPca()
    assertError(invoke("signOut"), code: "NO_CURRENT_ACCOUNT")
  }

  func testAcquireTokenSilentSingleWithoutSignedInUser() {
    createPca()
    assertError(
      invoke("acquireTokenSilent", ["scopes": ["openid"], "forceRefresh": true]),
      code: "NO_CURRENT_ACCOUNT")
  }

  func testAcquireTokenSilentMultipleWithUnknownIdentifier() {
    createPca("createMultipleAccountPca")
    assertError(
      invoke(
        "acquireTokenSilent",
        ["scopes": ["openid"], "identifier": "unknown", "authority": aadAuthority]),
      code: "NO_CURRENT_ACCOUNT")
  }

  func testAcquireTokenSilentMultipleWithoutIdentifier() {
    createPca("createMultipleAccountPca")
    assertError(
      invoke("acquireTokenSilent", ["scopes": ["openid"], "identifier": NSNull()]),
      code: "INVALID_DATA", messageContains: "acquireTokenSilent")
  }

  func testGetAccountsReturnsEmptyList() {
    createPca("createMultipleAccountPca")
    let value = invoke("getAccounts")
    XCTAssertEqual((value as? [Any])?.count, 0, "\(String(describing: value))")
  }

  func testGetAccountWithUnknownIdentifierReturnsError() {
    createPca("createMultipleAccountPca")
    assertError(invoke("getAccount", "unknown"), code: "NO_CURRENT_ACCOUNT")
  }

  func testRemoveAccountWithUnknownIdentifier() {
    createPca("createMultipleAccountPca")
    assertError(invoke("removeAccount", "unknown"), code: "NO_CURRENT_ACCOUNT")
  }

  func testIsSharedDeviceIsFalseOnSimulator() {
    createPca()
    XCTAssertEqual(invoke("isSharedDevice") as? Bool, false)
  }

  func testAcquireTokenWithUnparsableAuthorityOverride() {
    createPca()
    // Returns before any UI is shown: either no key window, or the bad authority.
    let value = invoke(
      "acquireToken", ["scopes": ["openid"], "prompt": "login", "authority": ""])
    let code = (value as? FlutterError)?.code
    XCTAssertTrue(
      code == "INVALID_AUTHORITY" || code == "UI_UNAVAILABLE", "\(String(describing: value))")
  }

  // MARK: - getMsalAuthority

  func testGetMsalAuthorityFollowsAuthorityType() throws {
    MsalAuth.authorityType = .aad
    XCTAssertTrue(try plugin.getMsalAuthority(authority: aadAuthority) is MSALAADAuthority)
    MsalAuth.authorityType = .b2c
    XCTAssertTrue(try plugin.getMsalAuthority(authority: b2cAuthority) is MSALB2CAuthority)
  }

  func testGetMsalAuthorityRejectsUnparsableUrl() {
    MsalAuth.authorityType = .aad
    XCTAssertThrowsError(try plugin.getMsalAuthority(authority: ""))
    MsalAuth.authorityType = .b2c
    XCTAssertThrowsError(try plugin.getMsalAuthority(authority: "http://contoso.b2clogin.com/tfp/x/y")) {
      let error = $0 as NSError
      XCTAssertEqual(error.domain, "INVALID_AUTHORITY")
      XCTAssertEqual(mapError(error).code, "INVALID_AUTHORITY")
      XCTAssertEqual(mapError(error).message, "invalid authority URL has been provided")
    }
  }

  // MARK: - MSAL error -> FlutterError mapping

  func testMsalErrorCodesMapToDartCodes() {
    let cases: [(MSALError, String)] = [
      (.userCanceled, "USER_CANCEL"),
      (.serverDeclinedScopes, "DECLINED_SCOPE"),
      (.serverProtectionPoliciesRequired, "PROTECTION_POLICY_REQUIRED"),
      (.interactionRequired, "UI_REQUIRED"),
      (.internal, "INTERNAL_ERROR"),
      (.workplaceJoinRequired, "WORKPLACE_JOIN_REQUIRED"),
      (.serverError, "SERVER_ERROR"),
      (.insufficientDeviceStrength, "INSUFFICIENT_DEVICE_STRENGTH"),
    ]
    for (msalCode, flutterCode) in cases {
      let error = mapError(
        msalError(msalCode, [
          MSALErrorDescriptionKey: "description",
          MSALCorrelationIDKey: "corr-id",
        ]))
      XCTAssertEqual(error.code, flutterCode)
      XCTAssertEqual(error.message, "description")
      XCTAssertEqual((error.details as? [String: Any])?["correlationId"] as? String, "corr-id")
    }
  }

  func testUnmappedMsalErrorUsesDomainAsCode() {
    let error = mapError(msalError(.mdmEnrollmentCompletedNeedsRetry, [MSALErrorDescriptionKey: "no broker"]))
    XCTAssertEqual(error.code, MSALErrorDomain)
    XCTAssertEqual(error.message, "no broker")
  }

  func testDeclinedScopeDetails() {
    let error = mapError(
      msalError(.serverDeclinedScopes, [
        MSALGrantedScopesKey: ["openid"],
        MSALDeclinedScopesKey: ["mail.read"],
      ]))
    let details = error.details as? [String: Any]
    XCTAssertEqual(details?["grantedScopes"] as? [String], ["openid"])
    XCTAssertEqual(details?["declinedScopes"] as? [String], ["mail.read"])
  }

  func testUiRequiredDetails() {
    let error = mapError(
      msalError(.interactionRequired, [
        MSALOAuthErrorKey: "invalid_grant",
        MSALOAuthSubErrorKey: "basic_action",
        MSALOAuthSubErrorDescriptionKey: "sub description",
      ]))
    let details = error.details as? [String: Any]
    XCTAssertEqual(details?["oauthError"] as? String, "invalid_grant")
    XCTAssertEqual(details?["oauthErrorDescription"] as? String, "sub description")
    XCTAssertEqual(details?["oauthSubErrorCode"] as? String, "basic_action")
  }

  func testProtectionPolicyRequiredDetails() {
    let error = mapError(
      msalError(.serverProtectionPoliciesRequired, [
        MSALDisplayableUserIdKey: "user@contoso.com",
        MSALHomeAccountIdKey: "uid.utid",
      ]))
    let details = error.details as? [String: Any]
    XCTAssertEqual(details?["accountUpn"] as? String, "user@contoso.com")
    XCTAssertEqual(details?["accountUserId"] as? String, "uid.utid")
    XCTAssertNil(details?["tenantId"])
    XCTAssertNil(details?["authorityUrl"])
  }

  func testServerErrorDetails() {
    let error = mapError(msalError(.serverError, [MSALHTTPResponseCodeKey: "503"]))
    XCTAssertEqual((error.details as? [String: Any])?["httpStatusCode"] as? Int, 503)
  }

  func testInternalErrorDetails() {
    let internalCode = MSALInternalError.internalErrorAmbiguousAccount.rawValue
    let error = mapError(msalError(.internal, [MSALInternalErrorCodeKey: internalCode]))
    XCTAssertEqual((error.details as? [String: Any])?["internalErrorCode"] as? Int, internalCode)
  }

  func testMsalErrorWithoutDescriptionHasNilMessage() {
    let error = mapError(msalError(.userCanceled))
    XCTAssertNil(error.message)
    XCTAssertEqual((error.details as? [String: Any])?.count, 0)
  }

  func testNonMsalErrorUsesDomainAndLocalizedDescription() {
    let error = mapError(
      NSError(domain: "SomeDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "boom"]))
    XCTAssertEqual(error.code, "SomeDomain")
    XCTAssertEqual(error.message, "boom")
    XCTAssertEqual((error.details as? [String: Any])?.count, 0)
  }

  // MARK: - Serialization

  private func makeAccount() -> MSALAccount {
    make(MSALAccount.self, [
      "identifier": "uid.utid",
      "username": "user@contoso.com",
      "accountClaims": ["name": "Jane Doe"],
    ])
  }

  func testAccountSerialization() {
    let dic = plugin.getCurrentAccountDic(makeAccount())
    XCTAssertEqual(dic["id"] as? String, "uid.utid")
    XCTAssertEqual(dic["username"] as? String, "user@contoso.com")
    XCTAssertEqual(dic["name"] as? String, "Jane Doe")
  }

  func testAccountSerializationWithoutClaims() {
    let dic = plugin.getCurrentAccountDic(make(MSALAccount.self, ["identifier": "id"]))
    XCTAssertEqual(dic["id"] as? String, "id")
    XCTAssertNil(dic["username"])
    XCTAssertNil(dic["name"])
  }

  func testAuthResultSerialization() throws {
    let correlationId = UUID()
    let expiresOn = Date(timeIntervalSince1970: 1_700_000_000.5)
    let result = make(MSALResult.self, [
      "accessToken": "access",
      "expiresOn": expiresOn,
      "idToken": "id-token",
      "scopes": ["openid", "profile"],
      "tenantProfile": make(MSALTenantProfile.self, ["tenantId": "tenant"]),
      "account": makeAccount(),
      "authority": try MSALAuthority(url: URL(string: aadAuthority)!),
      "correlationId": correlationId,
      "authScheme": MSALAuthenticationSchemeBearer(),
    ])

    let dic = plugin.getAuthResult(result)
    XCTAssertEqual(dic["accessToken"] as? String, "access")
    XCTAssertEqual(dic["authenticationScheme"] as? String, "Bearer")
    XCTAssertEqual(dic["expiresOn"] as? Int, 1_700_000_000_500)
    XCTAssertEqual(dic["idToken"] as? String, "id-token")
    XCTAssertEqual(dic["authority"] as? String, aadAuthority)
    XCTAssertEqual(dic["tenantId"] as? String, "tenant")
    XCTAssertEqual(dic["scopes"] as? [String], ["openid", "profile"])
    XCTAssertEqual(dic["correlationId"] as? String, correlationId.uuidString)
    XCTAssertEqual((dic["account"] as? [String: Any])?["id"] as? String, "uid.utid")
  }

  // MARK: - URL callbacks

  func testApplicationOpenUrlIgnoresNonMsalUrl() {
    XCTAssertFalse(
      plugin.application(UIApplication.shared, open: URL(string: "https://example.com")!))
  }

  // MARK: - CustomWebviewController

  func testCustomWebviewWithNavigationControls() {
    let controller = CustomWebviewController(config: [
      "title": "Sign in",
      "cancelButtonTitle": "Close",
      "showNavigationControls": true,
    ])
    controller.loadViewIfNeeded()

    let navigationBar = controller.view.subviews.compactMap { $0 as? UINavigationBar }.first
    let item = navigationBar?.items?.first
    XCTAssertEqual(item?.title, "Sign in")
    XCTAssertEqual(item?.leftBarButtonItem?.title, "Close")
    XCTAssertEqual(item?.rightBarButtonItems?.count, 2)
    XCTAssertTrue(item?.rightBarButtonItems?.allSatisfy { !$0.isEnabled } == true)
    XCTAssertTrue(controller.getWebView().isDescendant(of: controller.view))
    XCTAssertEqual(controller.preferredStatusBarStyle, .darkContent)

    // MSAL notifications close the controller; with nothing presented it is a no-op.
    NotificationCenter.default.post(name: Notification.Name("MSALWebAuthDidFailNotification"), object: nil)
    NotificationCenter.default.post(name: Notification.Name("MSALWebAuthDidCompleteNotification"), object: nil)
    controller.observeValue(forKeyPath: "canGoBack", of: nil, change: nil, context: nil)
    controller.observeValue(forKeyPath: "canGoForward", of: nil, change: nil, context: nil)
    XCTAssertTrue(item?.rightBarButtonItems?.allSatisfy { !$0.isEnabled } == true)
  }

  func testCustomWebviewWithoutNavigationControls() {
    let controller = CustomWebviewController(config: [:])
    controller.loadViewIfNeeded()
    let item = controller.view.subviews.compactMap { $0 as? UINavigationBar }.first?.items?.first
    XCTAssertNil(item?.title)
    XCTAssertNil(item?.rightBarButtonItems)
  }

  // MARK: - Web view session

  /// `signOut` relies on this to stop the WKWebView from signing the same account back in.
  func testClearWebViewSessionDeletesOnlyCookiesSentToTheGivenHosts() {
    let store = WKWebsiteDataStore.default().httpCookieStore
    func cookie(_ domain: String) -> HTTPCookie {
      HTTPCookie(properties: [.domain: domain, .path: "/", .name: "msal_auth_test", .value: "1"])!
    }
    let kept = ["example.com", "sub.login.microsoftonline.com", "notmicrosoftonline.com"]
    let deleted = ["login.microsoftonline.com", ".microsoftonline.com", ".login.live.com"]

    let done = expectation(description: "cookies cleared")
    var remaining: [String] = []
    let stored = DispatchGroup()
    for domain in kept + deleted {
      stored.enter()
      store.setCookie(cookie(domain)) { stored.leave() }
    }
    stored.notify(queue: .main) {
      self.plugin.clearWebViewSession(hosts: ["login.microsoftonline.com", "login.live.com"]) {
        store.getAllCookies { cookies in
          remaining = cookies.filter { $0.name == "msal_auth_test" }.map(\.domain)
          done.fulfill()
        }
      }
    }
    wait(for: [done], timeout: 10)

    XCTAssertEqual(Set(remaining), Set(kept))
    kept.forEach { store.delete(cookie($0)) }
  }
}
