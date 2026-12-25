package io.github.kevin_the_llm.sharedlogin

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * The line from [LoginProvider] to this app's Dart code, which knows the login.
 * All but [ask] runs on the main thread, so nothing here needs a lock.
 */
internal object LenderLine {
    private const val ANSWER_SECONDS = 20L

    private val mainThread = Handler(Looper.getMainLooper())

    /** An app can run several Flutter engines. Any that is ready can answer. */
    private val readyChannels = mutableListOf<MethodChannel>()
    private val waitingForReady = mutableListOf<(MethodChannel) -> Unit>()

    fun lenderReady(channel: MethodChannel) {
        if (channel !in readyChannels) readyChannels.add(channel)
        val waiting = waitingForReady.toList()
        waitingForReady.clear()
        waiting.forEach { askNow -> askNow(channel) }
    }

    fun lenderGone(channel: MethodChannel) {
        readyChannels.remove(channel)
    }

    /**
     * Asks Dart and waits, so never call it on the main thread. Null when no
     * answer came in time.
     */
    fun ask(question: Map<String, String?>, startEngine: () -> Unit): String? {
        val answer = CompletableFuture<String?>()
        mainThread.post {
            val channel = readyChannels.lastOrNull()
            if (channel != null) {
                sendQuestion(channel, question, answer)
            } else {
                waitingForReady.add { sendQuestion(it, question, answer) }
                startEngine()
            }
        }
        return try {
            answer.get(ANSWER_SECONDS, TimeUnit.SECONDS)
        } catch (tooSlow: TimeoutException) {
            null
        }
    }

    private fun sendQuestion(
        channel: MethodChannel,
        question: Map<String, String?>,
        answer: CompletableFuture<String?>,
    ) {
        val result = object : MethodChannel.Result {
            override fun success(result: Any?) {
                answer.complete(result as String?)
            }

            override fun error(code: String, message: String?, details: Any?) {
                answer.complete(null)
            }

            override fun notImplemented() {
                answer.complete(null)
            }
        }
        channel.invokeMethod("answer", question, result)
    }
}
