package com.example.msal_auth

import android.content.Context
import com.microsoft.identity.client.IAccount
import com.microsoft.identity.client.IAuthenticationResult
import com.microsoft.identity.client.IMultipleAccountPublicClientApplication
import com.microsoft.identity.client.ISingleAccountPublicClientApplication
import com.microsoft.identity.client.exception.MsalArgumentException
import com.microsoft.identity.client.exception.MsalClientException
import com.microsoft.identity.client.exception.MsalDeclinedScopeException
import com.microsoft.identity.client.exception.MsalException
import com.microsoft.identity.client.exception.MsalIntuneAppProtectionPolicyRequiredException
import com.microsoft.identity.client.exception.MsalServiceException
import com.microsoft.identity.client.exception.MsalUiRequiredException
import com.microsoft.identity.client.exception.MsalUnsupportedBrokerException
import com.microsoft.identity.client.exception.MsalUserCancelException
import com.microsoft.identity.common.java.util.SchemaUtil
import io.flutter.plugin.common.MethodChannel
import io.mockk.every
import io.mockk.mockk
import io.mockk.slot
import io.mockk.verify
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Date
import java.util.UUID

class MsalAuthTest {
    private val msal = MsalAuth(mockk<Context>(relaxed = true))
    private val result = mockk<MethodChannel.Result>(relaxed = true)

    private fun account(
        id: String = "id-1",
        username: String = "user@x.com",
        name: String? = "User",
    ): IAccount = mockk {
        every { this@mockk.id } returns id
        every { this@mockk.username } returns username
        every { claims } returns name?.let { mapOf("name" to it) }
        every { idToken } returns "id-token"
        every { authority } returns "https://login.microsoftonline.com/tid"
    }

    /** Captures the single `error(...)` reply and returns (code, message, details). */
    private fun errorReply(): Triple<String, String?, Map<*, *>?> {
        val code = slot<String>()
        val details = mutableListOf<Any?>()
        val message = mutableListOf<String?>()
        verify(exactly = 1) { result.error(capture(code), captureNullable(message), captureNullable(details)) }
        verify(exactly = 0) { result.success(any()) }
        return Triple(code.captured, message.single(), details.single() as Map<*, *>?)
    }

    private fun mapException(e: MsalException) = msal.setMsalException(e, result).let { errorReply() }

    // --- exception -> Flutter error mapping -------------------------------------------------

    @Test
    fun `user cancel maps to USER_CANCEL with correlationId key`() {
        val (code, _, details) = mapException(MsalUserCancelException())
        assertEquals("USER_CANCEL", code)
        assertTrue(details!!.containsKey("correlationId"))
    }

    @Test
    fun `declined scope sends granted and declined scopes`() {
        val (code, _, details) = mapException(
            MsalDeclinedScopeException(listOf("a"), listOf("b"), mockk(relaxed = true))
        )
        assertEquals("DECLINED_SCOPE", code)
        assertEquals(listOf("a"), details!!["grantedScopes"])
        assertEquals(listOf("b"), details["declinedScopes"])
    }

    @Test
    fun `intune policy maps to PROTECTION_POLICY_REQUIRED, not SERVICE_ERROR`() {
        val e = mockk<MsalIntuneAppProtectionPolicyRequiredException>(relaxed = true) {
            every { accountUpn } returns "upn"
            every { accountUserId } returns "uid"
            every { tenantId } returns "tid"
            every { authorityUrl } returns "https://a"
            every { correlationId } returns "corr"
        }
        val (code, _, details) = mapException(e)
        assertEquals("PROTECTION_POLICY_REQUIRED", code)
        assertEquals(
            mapOf(
                "correlationId" to "corr", "accountUpn" to "upn", "accountUserId" to "uid",
                "tenantId" to "tid", "authorityUrl" to "https://a",
            ),
            details,
        )
    }

    @Test
    fun `ui required sends oauthSubErrorCode`() {
        val (code, message, details) = mapException(MsalUiRequiredException("invalid_grant", "msg"))
        assertEquals("UI_REQUIRED", code)
        assertEquals("msg", message)
        assertTrue(details!!.containsKey("oauthSubErrorCode"))
        // Dart also reads oauthError / oauthErrorDescription; Android MSAL has no such getters,
        // so they are never sent and arrive as null.
        assertFalse(details.containsKey("oauthError"))
    }

    @Test
    fun `argument exception sends argumentName and operationName`() {
        val (code, _, details) = mapException(MsalArgumentException("op", "arg", "msg"))
        assertEquals("INVALID_ARGUMENT", code)
        assertEquals("arg", details!!["argumentName"])
        assertEquals("op", details["operationName"])
    }

    @Test
    fun `client exception sends errorCode`() {
        val (code, _, details) = mapException(MsalClientException("some_code", "msg"))
        assertEquals("CLIENT_ERROR", code)
        assertEquals("some_code", details!!["errorCode"])
    }

    @Test
    fun `service exception sends errorCode and int httpStatusCode`() {
        val (code, _, details) = mapException(MsalServiceException("svc", "msg", 503, null))
        assertEquals("SERVICE_ERROR", code)
        assertEquals("svc", details!!["errorCode"])
        assertEquals(503, details["httpStatusCode"])
    }

    @Test
    fun `unsupported broker sends activeBrokerPackageName`() {
        val e = mockk<MsalUnsupportedBrokerException>(relaxed = true) {
            every { activeBrokerPackageName } returns "com.azure.authenticator"
        }
        val (code, _, details) = mapException(e)
        assertEquals("UNSUPPORTED_BROKER", code)
        assertEquals("com.azure.authenticator", details!!["activeBrokerPackageName"])
    }

    @Test
    fun `other exceptions use the MSAL errorCode as Flutter code`() {
        val e = mockk<MsalException>(relaxed = true) { every { errorCode } returns "unknown_error" }
        val (code, _, details) = mapException(e)
        assertEquals("unknown_error", code)
        // Dart's INTERNAL_ERROR branch reads `internalErrorCode`, which Android never sends.
        assertFalse(details!!.containsKey("internalErrorCode"))
    }

    @Test
    fun `no current account error matches Dart code`() {
        msal.setNoCurrentAccountException(result)
        val (code, message, details) = errorReply()
        assertEquals("NO_CURRENT_ACCOUNT", code)
        assertEquals(MsalClientException.NO_CURRENT_ACCOUNT_ERROR_MESSAGE, message)
        assertNull(details)
    }

    // --- serialization ---------------------------------------------------------------------

    @Test
    fun `authentication result is serialized with all keys Dart reads`() {
        val acc = account()
        val corr = UUID.randomUUID()
        val auth = mockk<IAuthenticationResult> {
            every { accessToken } returns "at"
            every { authenticationScheme } returns "Bearer"
            every { expiresOn } returns Date(1234L)
            every { account } returns acc
            every { tenantId } returns "tid"
            every { scope } returns arrayOf("s1", "s2")
            every { correlationId } returns corr
        }
        val map = slot<Any>()
        msal.silentAuthenticationCallback(result).onSuccess(auth)
        verify(exactly = 1) { result.success(capture(map)) }

        assertEquals(
            mapOf(
                "accessToken" to "at",
                "authenticationScheme" to "Bearer",
                "expiresOn" to 1234L,
                "idToken" to "id-token",
                "authority" to "https://login.microsoftonline.com/tid",
                "tenantId" to "tid",
                "scopes" to listOf("s1", "s2"),
                "correlationId" to corr.toString(),
                "account" to mapOf("id" to "id-1", "username" to "user@x.com", "name" to "User"),
            ),
            map.captured,
        )
    }

    @Test
    fun `missing username and null claims serialize as null`() {
        msal.accountCallback(result)
            .onTaskCompleted(account(username = SchemaUtil.MISSING_FROM_THE_TOKEN_RESPONSE, name = null))
        verify(exactly = 1) {
            result.success(mapOf("id" to "id-1", "username" to null, "name" to null))
        }
    }

    @Test
    fun `getAccounts serializes a list of account maps`() {
        msal.loadAccountsCallback(result).onTaskCompleted(mutableListOf(account("a"), account("b")))
        val list = slot<Any>()
        verify(exactly = 1) { result.success(capture(list)) }
        assertEquals(listOf("a", "b"), (list.captured as List<*>).map { (it as Map<*, *>)["id"] })
    }

    // --- callbacks -------------------------------------------------------------------------

    @Test
    fun `interactive cancel replies USER_CANCEL`() {
        msal.authenticationCallback(result).onCancel()
        assertEquals("USER_CANCEL", errorReply().first)
    }

    @Test
    fun `interactive error is mapped`() {
        msal.authenticationCallback(result).onError(MsalClientException("c"))
        assertEquals("CLIENT_ERROR", errorReply().first)
    }

    @Test
    fun `sign out and remove account reply true or mapped error`() {
        msal.signOutCallback(result).onSignOut()
        msal.removeAccountCallback(result).onRemoved()
        verify(exactly = 2) { result.success(true) }

        val r2 = mockk<MethodChannel.Result>(relaxed = true)
        msal.signOutCallback(r2).onError(MsalClientException("c"))
        msal.removeAccountCallback(r2).onError(MsalClientException("c"))
        msal.loadAccountsCallback(r2).onError(MsalClientException("c"))
        msal.accountCallback(r2).onError(MsalClientException("c"))
        verify(exactly = 4) { r2.error("CLIENT_ERROR", any(), any()) }
    }

    @Test
    fun `single account PCA creation stores app and replies true`() {
        val app = mockk<ISingleAccountPublicClientApplication>()
        assertFalse(msal.isPcaInitialized())
        msal.singleAccountApplicationCreatedListener(result).onCreated(app)
        assertTrue(msal.isPcaInitialized())
        assertSame(app, msal.iSingleAccountPca)
        assertSame(app, msal.iPublicClientApplication)
        verify(exactly = 1) { result.success(true) }
    }

    @Test
    fun `multiple account PCA creation stores app and replies true`() {
        val app = mockk<IMultipleAccountPublicClientApplication>()
        msal.multipleAccountApplicationCreatedListener(result).onCreated(app)
        assertSame(app, msal.iMultipleAccountPca)
        assertSame(app, msal.iPublicClientApplication)
        verify(exactly = 1) { result.success(true) }
    }

    @Test
    fun `creating a PCA clears the other account mode's PCA`() {
        msal.singleAccountApplicationCreatedListener(result).onCreated(mockk())
        msal.multipleAccountApplicationCreatedListener(result).onCreated(mockk())
        assertNull(msal.iSingleAccountPca)
        msal.singleAccountApplicationCreatedListener(result).onCreated(mockk())
        assertNull(msal.iMultipleAccountPca)
    }

    @Test
    fun `PCA creation error is mapped and app stays uninitialized`() {
        msal.singleAccountApplicationCreatedListener(result).onError(MsalClientException("bad_config"))
        assertEquals("CLIENT_ERROR", errorReply().first)
        assertFalse(msal.isPcaInitialized())
    }

    // --- single-reply guarantee (#116) -----------------------------------------------------

    @Test
    fun `current account callback replies only once when MSAL fires several callbacks`() {
        val cb = msal.currentAccountCallback(result)
        cb.onAccountLoaded(account())
        cb.onAccountChanged(null, account("other"))
        cb.onError(MsalClientException("c"))
        cb.onAccountLoaded(null)
        verify(exactly = 1) { result.success(any()) }
        verify(exactly = 0) { result.error(any(), any(), any()) }
    }

    @Test
    fun `current account null replies NO_CURRENT_ACCOUNT once`() {
        val cb = msal.currentAccountCallback(result)
        cb.onAccountChanged(account(), null)
        cb.onAccountLoaded(account())
        assertEquals("NO_CURRENT_ACCOUNT", errorReply().first)
    }

    @Test
    fun `current account loaded null replies NO_CURRENT_ACCOUNT`() {
        msal.currentAccountCallback(result).onAccountLoaded(null)
        assertEquals("NO_CURRENT_ACCOUNT", errorReply().first)
    }

    @Test
    fun `current account error first wins`() {
        val cb = msal.currentAccountCallback(result)
        cb.onError(MsalClientException("c"))
        cb.onAccountLoaded(account())
        assertEquals("CLIENT_ERROR", errorReply().first)
    }
}
