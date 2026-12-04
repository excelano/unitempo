// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

package com.excelano.unitempo

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hands invitation files that a mail app opens or shares with Unitempo to
 * Dart over the files channel: "take" returns those that arrived before Dart
 * asked, each as {"content": ...}, and later ones arrive as "open" calls.
 */
class MainActivity : FlutterActivity() {
    private val pending = mutableListOf<Map<String, String>>()
    private var files: MethodChannel? = null
    private var dartReady = false
    private lateinit var google: GoogleAuthorization

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        google = GoogleAuthorization(this).also {
            it.register(flutterEngine.dartExecutor.binaryMessenger)
        }
        files = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.excelano.unitempo/files",
        ).also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(pending.toList())
                    pending.clear()
                    dartReady = true
                } else {
                    result.notImplemented()
                }
            }
        }
        take(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!::google.isInitialized ||
            !google.onActivityResult(requestCode, resultCode, data)
        ) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        take(intent)
    }

    private fun take(intent: Intent?) {
        if (intent == null) return
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> stream(intent)
            else -> null
        } ?: return
        if (uri.scheme == "com.excelano.unitempo") return
        val text = try {
            contentResolver.openInputStream(uri)?.use {
                it.readBytes().toString(Charsets.UTF_8)
            }
        } catch (e: Exception) {
            null
        } ?: return
        // Taken once, so a recreated activity does not open it again.
        intent.action = null
        val item = mapOf("content" to text)
        if (dartReady) {
            files?.invokeMethod("open", listOf(item))
        } else {
            pending.add(item)
        }
    }

    private fun stream(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
}
