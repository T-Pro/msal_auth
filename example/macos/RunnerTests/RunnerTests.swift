import Cocoa
import FlutterMacOS
import MSAL
import WebKit
import ObjectiveC
import XCTest

@testable import msal_auth

/// MSALAccount has no public initializer; this subclass is allocated through the
/// ObjC runtime and overrides the getters the plugin serializes.
private class FakeAccount: MSALAccount {
  var fakeIdentifier: String?
  var fakeUsername: String?
  var fakeClaims: [String: Any]?
  override var identifier: String? { fakeIdentifier }
  override var username: String? { fakeUsername }
  override var accountClaims: [String: Any]? { fakeClaims }

  static func make(id: String?, username: String?, claims: [String: Any]?) -> FakeAccount {
    let account = class_createInstance(FakeAccount.self, 0) as! FakeAccount
    account.fakeIdentifier = id
    account.fakeUsername = username
    account.fakeClaims = claims
    return account
  }
}

class RunnerTests: XCTestCase {
  private let clientId = "00000000-0000-0000-0000-000000000000"
  private let aadAuthority = "https://login.microsoftonline.com/common"
  private var plugin: MsalAuthPlugin!

  override func setUp() {
    super.setUp()
    plugin = MsalAuthPlugin()
    MsalAuth.publicClientApplication = nil
    MsalAuth.pcaType = nil
    MsalAuth.authorityType = nil
    MsalAuth.prefersEphemeralWebBrowserSession = false
    MSALGlobalConfig.brokerAvailability = .auto
  }

  override func tearDown() {
    MsalAuth.publicClientApplication = nil
    super.tearDown()
  }

  // MARK: - Helpers

  /// Invokes the plugin and returns the single value passed to `result`.
  /// Fails if `result` is called more than once (also checked after a short grace period).
  @discardableResult
  private func invoke(
    _ method: String, _ arguments: Any? = nil, timeout: TimeInterval = 10,
    file: StaticString = #filePath, line: UInt = #line
  ) -> Any? {
    let exp = expectation(description: "result for \(method)")
    exp.assertForOverFulfill = true
    var calls = 0
    var value: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: arguments)) { result in
      calls += 1
      value = result
      exp.fulfill()
    }
    wait(for: [exp], timeout: timeout)
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    XCTAssertEqual(calls, 1, "result must be called exactly once", file: file, line: line)
    return value
  }

  private func assertError(
    _ value: Any?, _ code: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    guard let error = value as? FlutterError else {
      return XCTFail("expected FlutterError \(code), got \(String(describing: value))",
                     file: file, line: line)
    }
    XCTAssertEqual(error.code, code, error.message ?? "", file: file, line: line)
  }

  private func mapped(_ error: NSError) -> FlutterError {
    var out: Any?
    var calls = 0
    plugin.setMsalError(error: error) { out = $0; calls += 1 }
    XCTAssertEqual(calls, 1)
    return out as! FlutterError
  }

  private func msalError(_ code: MSALError, _ info: [String: Any] = [:]) -> NSError {
    NSError(domain: MSALErrorDomain, code: code.rawValue, userInfo: info)
  }

  /// Creates a PCA or skips the test if the host cannot (e.g. keychain entitlement).
  private func createPca(_ method: String = "createSingleAccountPca", extra: [String: Any] = [:])
    throws
  {
    var args: [String: Any] = ["clientId": clientId, "authority": aadAuthority]
    args.merge(extra) { $1 }
    let value = invoke(method, args)
    if let error = value as? FlutterError, error.code == "PCA_INIT" {
      throw XCTSkip("PCA creation unavailable in test host: \(error.message ?? "")")
    }
    XCTAssertEqual(value as? Bool, true, "\(String(describing: value))")
  }

  /// Cache reads need keychain entitlements; ad-hoc signed hosts get errSecMissingEntitlement.
  private func invokeCache(_ method: String, _ arguments: Any? = nil) throws -> Any? {
    let value = invoke(method, arguments)
    if let error = value as? FlutterError, error.code == NSOSStatusErrorDomain {
      throw XCTSkip("keychain unavailable in test host: \(error.message ?? "")")
    }
    return value
  }

  // MARK: - Dispatch and argument validation

  func testUnknownMethodIsNotImplemented() {
    let value = invoke("getPlatformVersion")
    XCTAssertTrue((value as AnyObject) === (FlutterMethodNotImplemented as AnyObject))
  }

  func testInvalidArgumentsReturnInvalidData() {
    let cases: [(String, Any?)] = [
      ("createSingleAccountPca", nil),
      ("createMultipleAccountPca", "notADict"),
      ("createSingleAccountPca", ["authority": aadAuthority]),
      ("createSingleAccountPca", ["clientId": 42]),
      ("acquireToken", nil),
      ("acquireToken", ["prompt": "login"]),
      ("acquireToken", ["scopes": ["a"]]),
      ("acquireToken", ["scopes": "a", "prompt": "login"]),
      ("acquireTokenSilent", nil),
      ("acquireTokenSilent", ["identifier": "x"]),
      ("getAccount", nil),
      ("getAccount", ["identifier": "x"]),
      ("removeAccount", nil),
      ("removeAccount", 1),
    ]
    for (method, args) in cases {
      let value = invoke(method, args)
      assertError(value, "INVALID_DATA")
      XCTAssertEqual(
        (value as? FlutterError)?.message,
        "Invalid data has been provided on method \(method).")
    }
  }

  func testCallsBeforePcaReturnPcaInit() {
    let cases: [(String, Any?)] = [
      ("acquireToken", ["scopes": ["a"], "prompt": "login"]),
      ("acquireTokenSilent", ["scopes": ["a"]]),
      ("currentAccount", nil),
      ("signOut", nil),
      ("getAccount", "id"),
      ("getAccounts", nil),
      ("isSharedDevice", nil),
      ("removeAccount", "id"),
    ]
    for (method, args) in cases {
      assertError(invoke(method, args), "PCA_INIT")
    }
  }

  // MARK: - PCA creation

  func testEmptyAuthorityReturnsInvalidAuthority() {
    assertError(
      invoke("createSingleAccountPca", ["clientId": clientId, "authority": ""]),
      "INVALID_AUTHORITY")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testFailedCreateKeepsPreviousSettings() throws {
    try createPca(extra: ["prefersEphemeralWebBrowserSession": true, "broker": "webView"])
    let pca = MsalAuth.publicClientApplication
    XCTAssertEqual(MsalAuth.authorityType, .aad)
    XCTAssertTrue(MsalAuth.prefersEphemeralWebBrowserSession)
    XCTAssertEqual(MSALGlobalConfig.brokerAvailability, .none)

    assertError(
      invoke(
        "createMultipleAccountPca",
        ["clientId": clientId, "authority": "", "authorityType": "b2c",
         "prefersEphemeralWebBrowserSession": false, "broker": "msAuthenticator"]),
      "INVALID_AUTHORITY")
    XCTAssertTrue(MsalAuth.publicClientApplication === pca)
    XCTAssertEqual(MsalAuth.pcaType, .single)
    XCTAssertEqual(MsalAuth.authorityType, .aad)
    XCTAssertTrue(MsalAuth.prefersEphemeralWebBrowserSession)
    XCTAssertEqual(MSALGlobalConfig.brokerAvailability, .none)
  }

  func testNonHttpsB2cAuthorityIsRejected() {
    let value = invoke(
      "createSingleAccountPca",
      ["clientId": clientId, "authorityType": "b2c",
       "authority": "http://contoso.b2clogin.com/tfp/contoso.onmicrosoft.com/B2C_1_signin"])
    assertError(value, "INVALID_AUTHORITY")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testNonHttpsAadAuthorityIsRejectedByMsal() {
    let value = invoke(
      "createSingleAccountPca", ["clientId": clientId, "authority": "http://login.microsoftonline.com/common"])
    XCTAssertTrue(value is FlutterError, "\(String(describing: value))")
    XCTAssertNotEqual((value as? FlutterError)?.code, "PCA_INIT")
    XCTAssertNil(MsalAuth.publicClientApplication)
  }

  func testCreateSingleAccountPca() throws {
    try createPca("createSingleAccountPca")
    XCTAssertNotNil(MsalAuth.publicClientApplication)
    XCTAssertEqual(MsalAuth.pcaType, .single)
    XCTAssertEqual(MsalAuth.authorityType, .aad)
  }

  func testCreateMultipleAccountPcaWithoutAuthority() throws {
    let value = invoke("createMultipleAccountPca", ["clientId": clientId])
    if let error = value as? FlutterError, error.code == "PCA_INIT" {
      throw XCTSkip("PCA creation unavailable in test host: \(error.message ?? "")")
    }
    XCTAssertEqual(value as? Bool, true)
    XCTAssertEqual(MsalAuth.pcaType, .multiple)
  }

  func testB2cPcaUsesKnownAuthority() throws {
    let b2c = "https://contoso.b2clogin.com/tfp/contoso.onmicrosoft.com/B2C_1_signin"
    try createPca(extra: ["authority": b2c, "authorityType": "b2c"])
    let config = MsalAuth.publicClientApplication.configuration
    XCTAssertTrue(config.authority is MSALB2CAuthority)
    XCTAssertEqual(config.knownAuthorities.count, 1)
  }

  func testKeychainSharingGroupIsApplied() throws {
    let group = "com.example.msalAuthExample.shared"
    let value = invoke(
      "createSingleAccountPca",
      ["clientId": clientId, "authority": aadAuthority, "keychainSharingGroup": group])
    // An unentitled group may make MSAL refuse to create the PCA.
    if let error = value as? FlutterError {
      XCTAssertEqual(error.code, "PCA_INIT")
      throw XCTSkip("keychain group not entitled in test host: \(error.message ?? "")")
    }
    XCTAssertEqual(
      MsalAuth.publicClientApplication.configuration.cacheConfig.keychainSharingGroup, group)
  }

  // MARK: - Calls with a PCA and an empty cache

  func testSingleModeWithoutAccount() throws {
    try createPca("createSingleAccountPca")
    assertError(try invokeCache("currentAccount"), "NO_CURRENT_ACCOUNT")
    assertError(try invokeCache("signOut"), "NO_CURRENT_ACCOUNT")
    assertError(
      try invokeCache("acquireTokenSilent", ["scopes": ["User.Read"], "forceRefresh": true]),
      "NO_CURRENT_ACCOUNT")
  }

  func testMultipleModeWithoutAccount() throws {
    try createPca("createMultipleAccountPca")
    let accounts = try invokeCache("getAccounts")
    XCTAssertEqual((accounts as? [[String: Any]])?.count, 0, "\(String(describing: accounts))")
    assertError(
      try invokeCache("acquireTokenSilent", ["scopes": ["User.Read"], "identifier": "missing"]),
      "NO_CURRENT_ACCOUNT")
    assertError(try invokeCache("removeAccount", "missing"), "NO_CURRENT_ACCOUNT")
  }

  func testGetAccountUnknownIdentifierReturnsNoCurrentAccount() throws {
    try createPca("createMultipleAccountPca")
    assertError(try invokeCache("getAccount", "missing"), "NO_CURRENT_ACCOUNT")
  }

  func testMultipleModeSilentWithoutIdentifierReturnsInvalidData() throws {
    try createPca("createMultipleAccountPca")
    // Used to crash on a force unwrap; checked before any cache access.
    let value = invoke("acquireTokenSilent", ["scopes": ["User.Read"]])
    assertError(value, "INVALID_DATA")
    XCTAssertEqual(
      (value as? FlutterError)?.message, "Invalid data has been provided on method acquireTokenSilent.")
  }

  func testIsSharedDeviceRespondsOnce() throws {
    try createPca(extra: ["broker": "webView"])
    let value = invoke("isSharedDevice", nil, timeout: 30)
    XCTAssertTrue(value is Bool || value is FlutterError, "\(String(describing: value))")
  }

  func testAcquireTokenInvalidAuthorityOrNoUi() throws {
    try createPca()
    // Never reaches interactive login: either there is no window, or the authority is rejected.
    let value = invoke("acquireToken", ["scopes": ["User.Read"], "prompt": "login", "authority": ""])
    let code = (value as? FlutterError)?.code
    XCTAssertTrue(
      ["UI_UNAVAILABLE", "INVALID_AUTHORITY"].contains(code), "\(String(describing: value))")
  }

  func testAcquireTokenSilentInvalidAuthority() throws {
    // getMsalAuthority is shared by both token calls; empty string is the only invalid URL.
    MsalAuth.authorityType = .aad
    XCTAssertThrowsError(try plugin.getMsalAuthority(authority: "")) { error in
      XCTAssertEqual((error as NSError).domain, "INVALID_AUTHORITY")
      assertError(mapped(error as NSError), "INVALID_AUTHORITY")
    }
  }

  // MARK: - getMsalAuthority

  func testGetMsalAuthorityByType() throws {
    MsalAuth.authorityType = .aad
    let aad = try plugin.getMsalAuthority(authority: aadAuthority)
    XCTAssertFalse(aad is MSALB2CAuthority)
    XCTAssertEqual(aad.url.absoluteString, aadAuthority)

    MsalAuth.authorityType = .b2c
    let b2c = try plugin.getMsalAuthority(
      authority: "https://contoso.b2clogin.com/tfp/contoso.onmicrosoft.com/B2C_1_signin")
    XCTAssertTrue(b2c is MSALB2CAuthority)
  }

  func testGetMsalAuthorityRejectsNonHttpsB2c() throws {
    let http = "http://contoso.b2clogin.com/tfp/contoso.onmicrosoft.com/B2C_1_signin"
    MsalAuth.authorityType = .b2c
    XCTAssertThrowsError(try plugin.getMsalAuthority(authority: http)) { error in
      XCTAssertEqual((error as NSError).domain, "INVALID_AUTHORITY")
    }
    XCTAssertThrowsError(try plugin.getMsalAuthority(authority: "HTTP://x/tfp/y/z"))
    XCTAssertNoThrow(
      try plugin.getMsalAuthority(authority: http.replacingOccurrences(of: "http:", with: "HTTPS:")))
  }

  // MARK: - Error mapping

  func testMsalErrorCodeMapping() {
    let cases: [(MSALError, String)] = [
      (.userCanceled, "USER_CANCEL"),
      (.serverDeclinedScopes, "DECLINED_SCOPE"),
      (.serverProtectionPoliciesRequired, "PROTECTION_POLICY_REQUIRED"),
      (.interactionRequired, "UI_REQUIRED"),
      (.internal, "INTERNAL_ERROR"),
      (.workplaceJoinRequired, "WORKPLACE_JOIN_REQUIRED"),
      (.serverError, "SERVER_ERROR"),
      (.insufficientDeviceStrength, "INSUFFICIENT_DEVICE_STRENGTH"),
      (.mdmEnrollmentCompletedNeedsRetry, MSALErrorDomain),
    ]
    for (code, expected) in cases {
      let error = mapped(
        msalError(code, [MSALErrorDescriptionKey: "desc", MSALCorrelationIDKey: "corr"]))
      XCTAssertEqual(error.code, expected)
      XCTAssertEqual(error.message, "desc")
      XCTAssertEqual((error.details as? [String: Any])?["correlationId"] as? String, "corr")
    }
  }

  func testDeclinedScopesDetails() {
    let details = mapped(msalError(.serverDeclinedScopes, [
      MSALGrantedScopesKey: ["a"], MSALDeclinedScopesKey: ["b"],
    ])).details as? [String: Any]
    XCTAssertEqual(details?["grantedScopes"] as? [String], ["a"])
    XCTAssertEqual(details?["declinedScopes"] as? [String], ["b"])
  }

  func testProtectionPolicyRequiredDetails() {
    let details = mapped(msalError(.serverProtectionPoliciesRequired, [
      MSALDisplayableUserIdKey: "a@b.c", MSALHomeAccountIdKey: "uid.tid",
    ])).details as? [String: Any]
    XCTAssertEqual(details?["accountUpn"] as? String, "a@b.c")
    XCTAssertEqual(details?["accountUserId"] as? String, "uid.tid")
    XCTAssertNil(details?["tenantId"])
    XCTAssertNil(details?["authorityUrl"])
  }

  func testInteractionRequiredDetails() {
    let details = mapped(msalError(.interactionRequired, [
      MSALOAuthErrorKey: "invalid_grant", MSALOAuthSubErrorDescriptionKey: "sub desc",
      MSALOAuthSubErrorKey: "consent_required",
    ])).details as? [String: Any]
    XCTAssertEqual(details?["oauthError"] as? String, "invalid_grant")
    XCTAssertEqual(details?["oauthErrorDescription"] as? String, "sub desc")
    XCTAssertEqual(details?["oauthSubErrorCode"] as? String, "consent_required")
  }

  func testInternalErrorDetails() {
    let error = mapped(msalError(.internal, [MSALInternalErrorCodeKey: -42000]))
    XCTAssertEqual((error.details as? [String: Any])?["internalErrorCode"] as? Int, -42000)
    XCTAssertNil(error.message, "no MSALErrorDescriptionKey -> nil message")
  }

  func testServerErrorSendsHttpStatusCode() {
    let error = mapped(msalError(.serverError, [MSALHTTPResponseCodeKey: "500"]))
    XCTAssertEqual(error.code, "SERVER_ERROR")
    XCTAssertEqual((error.details as? [String: Any])?["httpStatusCode"] as? Int, 500)
  }

  func testNonMsalErrorUsesDomainAndLocalizedDescription() {
    let error = mapped(NSError(
      domain: "SomeDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "boom"]))
    XCTAssertEqual(error.code, "SomeDomain")
    XCTAssertEqual(error.message, "boom")
    XCTAssertEqual((error.details as? [String: Any])?.count, 0)
  }

  func testUnknownMsalCodeFallsBackToDomain() {
    let error = mapped(NSError(domain: MSALErrorDomain, code: 123_456, userInfo: nil))
    XCTAssertEqual(error.code, MSALErrorDomain)
  }

  // MARK: - Account serialization

  func testAccountSerialization() {
    let dic = plugin.getCurrentAccountDic(
      FakeAccount.make(id: "uid.tid", username: "a@b.c", claims: ["name": "Ada"]))
    XCTAssertEqual(dic["id"] as? String, "uid.tid")
    XCTAssertEqual(dic["username"] as? String, "a@b.c")
    XCTAssertEqual(dic["name"] as? String, "Ada")

    let empty = plugin.getCurrentAccountDic(FakeAccount.make(id: nil, username: nil, claims: nil))
    XCTAssertTrue(empty.isEmpty)
  }

  // MARK: - CustomWebviewController

  func testCustomWebviewControllerSetsUpWebView() {
    let controller = CustomWebviewController()
    _ = controller.view  // triggers loadView + viewDidLoad (empty view on macOS 14+)
    let webView = controller.getWebView()
    XCTAssertTrue(webView.superview === controller.view)
    XCTAssertTrue(webView.navigationDelegate === controller)
    XCTAssertTrue(webView.uiDelegate === controller)
    // Not presented: closing on MSAL notifications must be a no-op.
    NotificationCenter.default.post(name: Notification.Name("MSALWebAuthDidFailNotification"), object: nil)
    NotificationCenter.default.post(name: Notification.Name("MSALWebAuthDidCompleteNotification"), object: nil)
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
