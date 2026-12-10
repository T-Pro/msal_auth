package com.example.msal_auth

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.mockk.mockk
import io.mockk.verify
import org.junit.Test

class MsalAuthPluginTest {
    @Test
    fun `registers msal_auth channel on attach and clears it on detach`() {
        val messenger = mockk<BinaryMessenger>(relaxed = true)
        val binding = mockk<FlutterPlugin.FlutterPluginBinding>(relaxed = true) {
            io.mockk.every { binaryMessenger } returns messenger
        }
        val plugin = MsalAuthPlugin()

        plugin.onAttachedToEngine(binding)
        verify { messenger.setMessageHandler(eq("msal_auth"), isNull(inverse = true)) }

        plugin.onAttachedToActivity(mockk<ActivityPluginBinding>(relaxed = true))
        plugin.onDetachedFromActivityForConfigChanges()
        plugin.onReattachedToActivityForConfigChanges(mockk<ActivityPluginBinding>(relaxed = true))
        plugin.onDetachedFromActivity()

        plugin.onDetachedFromEngine(binding)
        verify { messenger.setMessageHandler("msal_auth", null) }
    }
}
