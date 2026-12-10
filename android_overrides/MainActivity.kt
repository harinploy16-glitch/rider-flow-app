package com.riderflow.app

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "rider_flow/intent"
    private var methodChannel: MethodChannel? = null
    private var pendingLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val data = pendingLink
                    pendingLink = null
                    result.success(data)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractIncoming(intent)?.let { pendingLink = it }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractIncoming(intent)?.let { text ->
            if (methodChannel != null) {
                methodChannel?.invokeMethod("onIncomingLink", text)
            } else {
                pendingLink = text
            }
        }
    }

    private fun extractIncoming(intent: Intent?): String? {
        if (intent == null) return null
        val extracted = when (intent.action) {
            Intent.ACTION_SEND -> {
                val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                listOfNotNull(subject, text).joinToString(" ").trim()
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = intent.getStringArrayListExtra(Intent.EXTRA_TEXT)
                list?.joinToString("\n\n")?.trim()
            }
            Intent.ACTION_VIEW -> intent.dataString?.trim()
            else -> null
        }
        return if (extracted.isNullOrBlank()) null else extracted
    }
}
