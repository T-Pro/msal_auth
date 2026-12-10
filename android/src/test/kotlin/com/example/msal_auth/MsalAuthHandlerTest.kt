package com.example.msal_auth

import android.app.Activity
import android.content.Context
import com.microsoft.identity.client.AcquireTokenParameters
import com.microsoft.identity.client.AcquireTokenSilentParameters
import com.microsoft.identity.client.IAccount
import com.microsoft.identity.client.ICurrentAccountResult
import com.microsoft.identity.client.IMultipleAccountPublicClientApplication
import com.microsoft.identity.client.IPublicClientApplication
import com.microsoft.identity.client.ISingleAccountPublicClientApplication
import com.microsoft.identity.client.Prompt
import com.microsoft.identity.client.PublicClientApplication
import com.microsoft.identity.client.configuration.AccountMode
import com.microsoft.identity.client.exception.MsalClientException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.slot
import io.mockk.unmockkAll
import io.mockk.verify
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class MsalAuthHandlerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val context = mockk<Context>(relaxed = true)
    private val msal = MsalAuth(context)
    private val handler = MsalAuthHandler(msal)
    private val result = mockk<MethodChannel.Result>(relaxed = true)

    /** Timeout for paths that reply from a background thread. */
    private val async = 2000L

    @After
    fun tearDown() = unmockkAll()

    private fun call(method: String, args: Any? = null) = handler.onMethodCall(MethodCall(method, args), result)

    private fun account(id: String = "id-1"): IAccount = mockk(relaxed = true) {
        every { this@mockk.id } returns id
        every { authority } returns "https://login.microsoftonline.com/cached"
    }

    private fun singleMode(): ISingleAccountPublicClientApplication {
        val app = mockk<ISingleAccountPublicClientApplication>(relaxed = true) {
            every { configuration.accountMode } returns AccountMode.SINGLE
        }
        msal.iSingleAccountPca = app
        msal.iPublicClientApplication = app
        return app
    }

    private fun multipleMode(): IMultipleAccountPublicClientApplication {
        val app = mockk<IMultipleAccountPublicClientApplication>(relaxed = true) {
            every { configuration.accountMode } returns AccountMode.MULTIPLE
        }
        msal.iMultipleAccountPca = app
        msal.iPublicClientApplication = app
        return app
    }

    // --- dispatch --------------------------------------------------------------------------

    @Test
    fun `unknown method is notImplemented`() {
        call("nope")
        verify(exactly = 1) { result.notImplemented() }
    }

    @Test
    fun `every method replies PCA_INIT when the PCA is not created`() {
        val sync = listOf("currentAccount", "signOut", "getAccount", "getAccounts", "isSharedDevice")
        val args = mapOf("getAccount" to "id")
        for (method in sync) {
            val r = mockk<MethodChannel.Result>(relaxed = true)
            handler.onMethodCall(MethodCall(method, args[method]), r)
            verify(exactly = 1) {
                r.error("PCA_INIT", "PublicClientApplication should be initialized to call $method.", null)
            }
        }

        val async = mapOf(
            "acquireToken" to mapOf("scopes" to listOf("s")),
            "acquireTokenSilent" to mapOf("scopes" to listOf("s")),
            "removeAccount" to "id",
        )
        for ((method, a) in async) {
            val r = mockk<MethodChannel.Result>(relaxed = true)
            handler.onMethodCall(MethodCall(method, a), r)
            verify(timeout = this.async, exactly = 1) {
                r.error("PCA_INIT", "PublicClientApplication should be initialized to call $method.", null)
            }
        }
    }

    @Test(expected = NullPointerException::class)
    fun `missing scopes throws, which MethodChannel turns into an error reply`() {
        call("acquireTokenSilent", emptyMap<String, Any>())
    }

    @Test(expected = NullPointerException::class)
    fun `missing config throws`() {
        call("createSingleAccountPca", emptyMap<String, Any>())
    }

    @Test(expected = ClassCastException::class)
    fun `getAccount with non-string argument throws`() {
        call("getAccount", mapOf("identifier" to "id"))
    }

    // --- PCA creation ----------------------------------------------------------------------

    @Test
    fun `createSingleAccountPca writes config json and replies via MSAL listener`() {
        every { context.cacheDir } returns tmp.root
        mockkStatic(PublicClientApplication::class)
        val listener = slot<IPublicClientApplication.ISingleAccountApplicationCreatedListener>()
        val file = slot<File>()
        every {
            PublicClientApplication.createSingleAccountPublicClientApplication(any<Context>(), capture(file), capture(listener))
        } answers {}

        call("createSingleAccountPca", mapOf("config" to hashMapOf("client_id" to "abc")))

        assertEquals("{\"client_id\":\"abc\"}", file.captured.readText())
        verify(exactly = 0) { result.success(any()) }
        val app = mockk<ISingleAccountPublicClientApplication>()
        listener.captured.onCreated(app)
        verify(exactly = 1) { result.success(true) }
        assertTrue(msal.isPcaInitialized())
    }

    @Test
    fun `createSingleAccountPca is a no-op success when already in single mode`() {
        every { context.cacheDir } returns tmp.root
        mockkStatic(PublicClientApplication::class)
        singleMode()
        call("createSingleAccountPca", mapOf("config" to hashMapOf<String, Any>()))
        verify(exactly = 1) { result.success(true) }
        verify(exactly = 0) {
            PublicClientApplication.createSingleAccountPublicClientApplication(any<Context>(), any<File>(), any())
        }
    }

    @Test
    fun `createMultipleAccountPca creates a new PCA when current one is single mode`() {
        every { context.cacheDir } returns tmp.root
        mockkStatic(PublicClientApplication::class)
        val listener = slot<IPublicClientApplication.IMultipleAccountApplicationCreatedListener>()
        every {
            PublicClientApplication.createMultipleAccountPublicClientApplication(any<Context>(), any<File>(), capture(listener))
        } answers {}
        singleMode()

        call("createMultipleAccountPca", mapOf("config" to hashMapOf<String, Any>()))

        listener.captured.onError(MsalClientException("bad_config"))
        verify(exactly = 1) { result.error("CLIENT_ERROR", any(), any()) }
        verify(exactly = 0) { result.success(any()) }
    }

    // --- acquireToken ----------------------------------------------------------------------

    private fun acquireTokenWith(args: Map<String, Any?>): AcquireTokenParameters {
        val app = singleMode()
        msal.setActivity(mockk<Activity>(relaxed = true))
        val params = slot<AcquireTokenParameters>()
        call("acquireToken", mapOf("scopes" to listOf("User.Read")) + args)
        verify(timeout = async, exactly = 1) { app.acquireToken(capture(params)) }
        return params.captured
    }

    @Test
    fun `prompt strings map to MSAL prompts`() {
        val cases = mapOf(
            "selectAccount" to Prompt.SELECT_ACCOUNT,
            "login" to Prompt.LOGIN,
            "consent" to Prompt.CONSENT,
            "create" to Prompt.CREATE,
            "whenRequired" to Prompt.WHEN_REQUIRED,
            "garbage" to Prompt.WHEN_REQUIRED,
        )
        for ((arg, expected) in cases) {
            assertEquals(arg, expected, acquireTokenWith(mapOf("prompt" to arg)).prompt)
        }
        assertEquals(Prompt.WHEN_REQUIRED, acquireTokenWith(emptyMap()).prompt)
    }

    @Test
    fun `acquireToken passes scopes, loginHint and authority`() {
        val p = acquireTokenWith(mapOf("loginHint" to "me@x.com", "authority" to "https://auth"))
        assertEquals(listOf("User.Read"), p.scopes)
        assertEquals("me@x.com", p.loginHint)
        assertEquals("https://auth", p.authority)
        assertTrue(p.callback != null)
    }

    @Test
    fun `acquireToken without authority leaves it unset`() {
        assertNull(acquireTokenWith(emptyMap()).authority)
    }

    @Test
    fun `acquireToken without an attached activity replies UI_UNAVAILABLE`() {
        val app = singleMode()
        call("acquireToken", mapOf("scopes" to listOf("User.Read")))
        verify(timeout = async, exactly = 1) { result.error("UI_UNAVAILABLE", any(), null) }
        verify(exactly = 0) { app.acquireToken(any<AcquireTokenParameters>()) }
    }

    // --- acquireTokenSilent ----------------------------------------------------------------

    private fun silentArgs(vararg extra: Pair<String, Any?>) =
        mapOf<String, Any?>("scopes" to listOf("User.Read")) + extra

    @Test
    fun `silent in single mode uses current account and cached authority`() {
        val app = singleMode()
        val acc = account()
        every { app.currentAccount } returns mockk<ICurrentAccountResult> { every { currentAccount } returns acc }
        val params = slot<AcquireTokenSilentParameters>()

        call("acquireTokenSilent", silentArgs())

        verify(timeout = async, exactly = 1) { app.acquireTokenSilentAsync(capture(params)) }
        assertEquals(acc, params.captured.account)
        assertEquals("https://login.microsoftonline.com/cached", params.captured.authority)
        assertFalse(params.captured.forceRefresh)
    }

    @Test
    fun `silent forwards authority override and forceRefresh`() {
        val app = singleMode()
        val acc = account()
        every { app.currentAccount } returns mockk<ICurrentAccountResult> { every { currentAccount } returns acc }
        val params = slot<AcquireTokenSilentParameters>()

        call("acquireTokenSilent", silentArgs("authority" to "https://b2c", "forceRefresh" to true))

        verify(timeout = async, exactly = 1) { app.acquireTokenSilentAsync(capture(params)) }
        assertEquals("https://b2c", params.captured.authority)
        assertTrue(params.captured.forceRefresh)
    }

    @Test
    fun `silent in single mode with no signed-in account replies NO_CURRENT_ACCOUNT`() {
        val app = singleMode()
        every { app.currentAccount } returns mockk<ICurrentAccountResult> { every { currentAccount } returns null }
        call("acquireTokenSilent", silentArgs())
        verify(timeout = async, exactly = 1) { result.error("NO_CURRENT_ACCOUNT", any(), null) }
    }

    @Test
    fun `silent maps MsalException thrown by blocking account lookup`() {
        val app = singleMode()
        every { app.currentAccount } throws MsalClientException("io_error")
        call("acquireTokenSilent", silentArgs())
        verify(timeout = async, exactly = 1) { result.error("CLIENT_ERROR", any(), any()) }
    }

    @Test
    fun `silent in multiple mode looks up account by identifier`() {
        val app = multipleMode()
        val acc = account("abc")
        every { app.getAccount("abc") } returns acc
        val params = slot<AcquireTokenSilentParameters>()

        call("acquireTokenSilent", silentArgs("identifier" to "abc"))

        verify(timeout = async, exactly = 1) { app.acquireTokenSilentAsync(capture(params)) }
        assertEquals(acc, params.captured.account)
    }

    @Test
    fun `silent in multiple mode with unknown identifier replies NO_CURRENT_ACCOUNT`() {
        val app = multipleMode()
        every { app.getAccount("missing") } returns null
        call("acquireTokenSilent", silentArgs("identifier" to "missing"))
        verify(timeout = async, exactly = 1) { result.error("NO_CURRENT_ACCOUNT", any(), null) }
    }

    @Test
    fun `silent in multiple mode without identifier replies INVALID_DATA`() {
        multipleMode()
        call("acquireTokenSilent", silentArgs())
        verify(timeout = async, exactly = 1) { result.error("INVALID_DATA", any(), null) }
    }

    @Test
    fun `silent replies INTERRUPTED when the blocking account lookup is interrupted`() {
        val app = multipleMode()
        every { app.getAccount("abc") } throws InterruptedException()
        call("acquireTokenSilent", silentArgs("identifier" to "abc"))
        verify(timeout = async, exactly = 1) { result.error("INTERRUPTED", any(), null) }
    }

    // --- account APIs ----------------------------------------------------------------------

    @Test
    fun `currentAccount delegates to single PCA`() {
        val app = singleMode()
        call("currentAccount")
        verify(exactly = 1) { app.getCurrentAccountAsync(any()) }
    }

    @Test
    fun `account APIs on the wrong-mode PCA reply PCA_INIT`() {
        multipleMode()
        call("currentAccount")
        call("signOut")
        singleMode()
        msal.iMultipleAccountPca = null
        call("getAccount", "abc")
        call("getAccounts")
        call("removeAccount", "abc")
        for (method in listOf("currentAccount", "signOut", "getAccount", "getAccounts", "removeAccount")) {
            verify(timeout = async, exactly = 1) {
                result.error("PCA_INIT", "PublicClientApplication should be initialized to call $method.", null)
            }
        }
    }

    @Test
    fun `signOut delegates to single PCA`() {
        val app = singleMode()
        call("signOut")
        verify(exactly = 1) { app.signOut(any<ISingleAccountPublicClientApplication.SignOutCallback>()) }
    }

    @Test
    fun `getAccount and getAccounts delegate to multiple PCA`() {
        val app = multipleMode()
        call("getAccount", "abc")
        call("getAccounts")
        verify(exactly = 1) { app.getAccount("abc", any<IMultipleAccountPublicClientApplication.GetAccountCallback>()) }
        verify(exactly = 1) { app.getAccounts(any()) }
    }

    @Test
    fun `removeAccount looks up the account and removes it`() {
        val app = multipleMode()
        val acc = account("abc")
        every { app.getAccount("abc") } returns acc
        call("removeAccount", "abc")
        verify(timeout = async, exactly = 1) {
            app.removeAccount(acc, any<IMultipleAccountPublicClientApplication.RemoveAccountCallback>())
        }
    }

    @Test
    fun `removeAccount maps MsalException from lookup`() {
        val app = multipleMode()
        every { app.getAccount("abc") } throws MsalClientException("io_error")
        call("removeAccount", "abc")
        verify(timeout = async, exactly = 1) { result.error("CLIENT_ERROR", any(), any()) }
    }

    @Test
    fun `isSharedDevice replies with PCA value`() {
        val app = singleMode()
        every { app.isSharedDevice } returns true
        call("isSharedDevice")
        verify(exactly = 1) { result.success(true) }
    }
}
