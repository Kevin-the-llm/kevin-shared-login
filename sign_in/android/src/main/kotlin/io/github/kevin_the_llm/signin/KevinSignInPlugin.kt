package io.github.kevin_the_llm.signin

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Connects lib/src/android_phone.dart to Android. */
class KevinSignInPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private val mainThread = Handler(Looper.getMainLooper())
    private val diskThread: ExecutorService = Executors.newSingleThreadExecutor()
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var vault: Vault

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        vault = Vault(context)
        channel = MethodChannel(binding.binaryMessenger, "io.github.kevin_the_llm/sign_in")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        diskThread.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readSecret" -> answerFromDisk(result) { vault.read(nameIn(call)) }
            "writeSecret" -> answerFromDisk(result) {
                vault.write(nameIn(call), call.argument<String>("value"))
                null
            }
            "readPhoneCas" -> answerFromDisk(result) { ServerCa.describe(context) }
            "usePhoneCas" -> answerFromDisk(result) {
                ServerCa.setUsesPhoneCas(context, call.argument<Boolean>("on") == true)
                ServerCa.describe(context)
            }
            else -> result.notImplemented()
        }
    }

    private fun nameIn(call: MethodCall): String = requireNotNull(call.argument<String>("name"))

    /** Runs [work] off the main thread, because it reads or writes files. */
    private fun answerFromDisk(result: MethodChannel.Result, work: () -> Any?) {
        diskThread.execute {
            try {
                val answer = work()
                mainThread.post { result.success(answer) }
            } catch (error: Exception) {
                // Only the kind of error: a message could hold a secret.
                val errorName = error.javaClass.simpleName
                Log.w("KevinSignIn", "A call from Dart failed: $errorName")
                mainThread.post { result.error("sign_in", errorName, null) }
            }
        }
    }
}
