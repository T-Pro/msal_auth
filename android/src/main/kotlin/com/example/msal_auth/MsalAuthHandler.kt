package com.example.msal_auth

import com.google.gson.Gson
import com.microsoft.identity.client.AcquireTokenParameters
import com.microsoft.identity.client.AcquireTokenSilentParameters
import com.microsoft.identity.client.MultipleAccountPublicClientApplication
import com.microsoft.identity.client.Prompt
import com.microsoft.identity.client.SingleAccountPublicClientApplication
import com.microsoft.identity.client.configuration.AccountMode
import com.microsoft.identity.client.exception.MsalException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Handler for the plugin. manages the method calls from Flutter.
 */
class MsalAuthHandler(private val msal: MsalAuth) : MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel

    /**
     * Initializes the method channel & sets the handler.
     *
     * @param messenger the binary messenger from Engine.
     */
    fun initialize(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "msal_auth")
        channel.setMethodCallHandler(this)
    }

    /**
     * Removes the method call handler.
     */
    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "createSingleAccountPca", "createMultipleAccountPca" -> {
                val config = call.argument<HashMap<String, Any>>("config")!!
                val configFile = File(msal.context.cacheDir, "msal_config.json").apply {
                    writeText(Gson().toJson(config))
                }
                if (call.method == "createSingleAccountPca") {
                    createSingleAccountPca(configFile, result)
                } else {
                    createMultipleAccountPca(configFile, result)
                }
            }

            "acquireToken" -> {
                val scopes: List<String> = call.argument<List<String>>("scopes")!!.toList()
                val promptArg: String? = call.argument("prompt")
                val loginHint: String? = call.argument("loginHint")
                val authority: String? = call.argument("authority")

                val prompt: Prompt = when (promptArg) {
                    "selectAccount" -> Prompt.SELECT_ACCOUNT
                    "login" -> Prompt.LOGIN
                    "consent" -> Prompt.CONSENT
                    "create" -> Prompt.CREATE
                    else -> Prompt.WHEN_REQUIRED
                }
                runOnBackgroundThread(result) { acquireToken(scopes, prompt, loginHint, authority, result) }
            }

            "acquireTokenSilent" -> {
                val scopes: List<String> = call.argument<List<String>>("scopes")!!.toList()
                val identifier: String? = call.argument("identifier")
                val authority: String? = call.argument("authority")
                val forceRefresh: Boolean = call.argument("forceRefresh") ?: false
                runOnBackgroundThread(result) {
                    acquireTokenSilent(scopes, identifier, authority, forceRefresh, result)
                }
            }

            "currentAccount" -> getCurrentAccount(result)

            "signOut" -> signOut(result)

            "getAccount" -> {
                val identifier = call.arguments as String
                getAccount(identifier, result)
            }

            "getAccounts" -> getAccounts(result)

            "removeAccount" -> {
                val identifier = call.arguments as String
                runOnBackgroundThread(result) { removeAccount(identifier, result) }
            }

            "isSharedDevice" -> isSharedDevice(result)

            else -> result.notImplemented()
        }
    }

    /**
     * Creates a single account public client application.
     *
     * @param configFile the JSON configuration file.
     * @param result the result of the method call.
     */
    private fun createSingleAccountPca(configFile: File, result: MethodChannel.Result) {
        if (msal.isPcaInitialized() && msal.getAccountMode() == AccountMode.SINGLE) {
            result.success(true)
            return
        }

        SingleAccountPublicClientApplication.createSingleAccountPublicClientApplication(
            msal.context,
            configFile,
            msal.singleAccountApplicationCreatedListener(result)
        )
    }

    /**
     * Creates a multiple account public client application.
     *
     * @param configFile the JSON configuration file.
     * @param result the result of the method call.
     */
    private fun createMultipleAccountPca(configFile: File, result: MethodChannel.Result) {
        if (msal.isPcaInitialized() && msal.getAccountMode() == AccountMode.MULTIPLE) {
            result.success(true)
            return
        }

        MultipleAccountPublicClientApplication.createMultipleAccountPublicClientApplication(
            msal.context,
            configFile,
            msal.multipleAccountApplicationCreatedListener(result)
        )
    }

    /**
     * Acquires a token using the provided scopes, prompt and login hint.
     *
     * @param scopes the list of scopes.
     * @param prompt the prompt to use.
     * @param loginHint username, email or unique identifier.
     * @param authority authority URL to override default authority.
     * @param result the result of the method call.
     */
    private fun acquireToken(
        scopes: List<String>,
        prompt: Prompt,
        loginHint: String?,
        authority: String?,
        result: MethodChannel.Result
    ) {
        if (!msal.isPcaInitialized()) {
            setPcaInitError("acquireToken", result)
            return
        }

        if (!msal.isActivityAttached()) {
            result.error("UI_UNAVAILABLE", "Cannot present authentication UI. No activity is attached.", null)
            return
        }

        msal.activity.let {
            val builder = AcquireTokenParameters.Builder()
            builder.startAuthorizationFromActivity(it)
                .withScopes(scopes.toList())
                .withPrompt(prompt)
                .withLoginHint(loginHint)
                .apply {
                    // If authority is provided, set it to the builder
                    if (authority != null) fromAuthority(authority)
                }
                .withCallback(msal.authenticationCallback(result))

            val acquireTokenParameters = builder.build()
            msal.iPublicClientApplication.acquireToken(acquireTokenParameters)
        }
    }

    /**
     * Acquire token silently.
     *
     * @param scopes the list of scopes.
     * @param identifier Account identifier.
     * @param authority authority URL to override cached account's authority.
     * @param forceRefresh whether to skip the cached access token and refresh it.
     * @param result the result of the method call.
     */
    private fun acquireTokenSilent(
        scopes: List<String>,
        identifier: String? = null,
        authority: String?,
        forceRefresh: Boolean,
        result: MethodChannel.Result
    ) {
        if (!msal.isPcaInitialized()) {
            setPcaInitError("acquireTokenSilent", result)
            return
        }

        if (msal.iSingleAccountPca != null) {
            msal.iSingleAccountPca!!.currentAccount?.let { accountResult ->
                val currentAccount = accountResult.currentAccount
                if (currentAccount != null) {
                    val builder = AcquireTokenSilentParameters.Builder()
                    builder.withScopes(scopes.toList())
                        .forAccount(currentAccount)
                        .fromAuthority(authority ?: currentAccount.authority)
                        .forceRefresh(forceRefresh)
                        .withCallback(msal.silentAuthenticationCallback(result))
                    val acquireTokenParameters = builder.build()
                    msal.iPublicClientApplication.acquireTokenSilentAsync(acquireTokenParameters)
                } else {
                    msal.setNoCurrentAccountException(result)
                }
            }
        } else if (msal.iMultipleAccountPca != null) {
            if (identifier == null) {
                result.error("INVALID_DATA", "Invalid data has been provided on method acquireTokenSilent.", null)
                return
            }
            msal.iMultipleAccountPca!!.getAccount(identifier)?.let { account ->
                val builder = AcquireTokenSilentParameters.Builder()
                builder.withScopes(scopes.toList())
                    .forAccount(account)
                    .fromAuthority(authority ?: account.authority)
                    .forceRefresh(forceRefresh)
                    .withCallback(msal.silentAuthenticationCallback(result))
                val acquireTokenParameters = builder.build()
                msal.iPublicClientApplication.acquireTokenSilentAsync(acquireTokenParameters)
            } ?: msal.setNoCurrentAccountException(result)
        }
    }

    /**
     * Get current signed in account. only applicable for single account mode.
     *
     * @param result the result of the method call.
     */
    private fun getCurrentAccount(result: MethodChannel.Result) {
        // Also covers a PCA created in the other account mode.
        val pca = msal.iSingleAccountPca ?: return setPcaInitError("currentAccount", result)

        pca.getCurrentAccountAsync(msal.currentAccountCallback(result))
    }

    /**
     * Sign outs the current account. only applicable for single account mode.
     *
     * @param result the result of the method call.
     */
    private fun signOut(result: MethodChannel.Result) {
        // Also covers a PCA created in the other account mode.
        val pca = msal.iSingleAccountPca ?: return setPcaInitError("signOut", result)

        pca.signOut(msal.signOutCallback(result))
    }

    /**
     * Get account details of given identifier. only applicable for multiple account mode.
     *
     * @param identifier Account identifier.
     * @param result the result of the method call.
     */
    private fun getAccount(identifier: String, result: MethodChannel.Result) {
        // Also covers a PCA created in the other account mode.
        val pca = msal.iMultipleAccountPca ?: return setPcaInitError("getAccount", result)

        pca.getAccount(identifier, msal.accountCallback(result))
    }

    /**
     * Get all accounts. only applicable for multiple account mode.
     *
     * @param result the result of the method call.
     */
    private fun getAccounts(result: MethodChannel.Result) {
        // Also covers a PCA created in the other account mode.
        val pca = msal.iMultipleAccountPca ?: return setPcaInitError("getAccounts", result)

        pca.getAccounts(msal.loadAccountsCallback(result))
    }

    /**
     * Remove account of given identifier. only applicable for multiple account mode.
     *
     * @param identifier Account identifier.
     * @param result the result of the method call.
     */
    private fun removeAccount(identifier: String, result: MethodChannel.Result) {
        // Also covers a PCA created in the other account mode.
        val pca = msal.iMultipleAccountPca ?: return setPcaInitError("removeAccount", result)

        val account = pca.getAccount(identifier)
        pca.removeAccount(account, msal.removeAccountCallback(result))
    }

    /**
     * Check if the device is shared.
     *
     * @param result the result of the method call.
     */
    private fun isSharedDevice(result: MethodChannel.Result) {
        if (!msal.isPcaInitialized()) {
            setPcaInitError("isSharedDevice", result)
            return
        }

        result.success(msal.iPublicClientApplication.isSharedDevice)
    }

    /**
     * Runs [block] on a background thread. Account lookups used by [block] are blocking calls
     * that throw [MsalException] instead of using a callback, which would crash the thread.
     *
     * @param result the result of the method call.
     * @param block the work to run.
     */
    private fun runOnBackgroundThread(result: MethodChannel.Result, block: () -> Unit) {
        Thread {
            try {
                block()
            } catch (exception: MsalException) {
                msal.setMsalException(exception, result)
            } catch (exception: InterruptedException) {
                result.error("INTERRUPTED", exception.localizedMessage, null)
            }
        }.start()
    }

    /**
     * Set the error for public client app is not initialized.
     * This is a custom exception created at Dart side.
     *
     * @param methodName the name of the method called.
     * @param result the result of the method call.
     */
    private fun setPcaInitError(methodName: String, result: MethodChannel.Result) {
        result.error(
            "PCA_INIT",
            "PublicClientApplication should be initialized to call $methodName.",
            null
        )
    }
}