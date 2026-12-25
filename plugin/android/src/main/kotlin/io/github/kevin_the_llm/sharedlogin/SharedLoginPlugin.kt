package io.github.kevin_the_llm.sharedlogin

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Connects lib/kevin_shared_login.dart to Android. */
class SharedLoginPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private val mainThread = Handler(Looper.getMainLooper())

    /** Asking waits for another app, so it can't be on the main thread. */
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private lateinit var channel: MethodChannel
    private lateinit var otherApps: OtherApps

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        otherApps = OtherApps(binding.applicationContext)
        channel = MethodChannel(binding.binaryMessenger, "io.github.kevin_the_llm/shared_login")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LenderLine.lenderGone(channel)
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startLending" -> {
                LenderLine.lenderReady(channel)
                result.success(null)
            }
            "ask" -> worker.execute { ask(call, result) }
            else -> result.notImplemented()
        }
    }

    /** Asks one app, and replies on the main thread, as Flutter requires. */
    private fun ask(call: MethodCall, result: MethodChannel.Result) {
        val app = requireNotNull(call.argument<String>("app"))
        val question = requireNotNull(call.argument<String>("question"))
        try {
            val answer = otherApps.ask(app, question, call.argument<String>(REFUSED_TOKEN))
            mainThread.post { result.success(answer) }
        } catch (error: Exception) {
            // Only the kind of error: a message could hold a token.
            mainThread.post { result.error("no_answer", error.javaClass.simpleName, null) }
        }
    }
}
