package io.github.kevin_the_llm.sharedlogin

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.Signature
import android.os.Bundle
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowBinder

private const val MAIL = "io.github.kevin_the_llm.kevinmail"
private const val CALENDAR = "io.github.kevin_the_llm.kevincalendar"
private const val CALENDAR_UID = 10_201
private const val OTHER_UID = 10_202

/** Stands in for Dart: remembers the question and answers it. */
private class FakeDart : BinaryMessenger {
    var question: MethodCall? = null

    override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)

    override fun send(channel: String, message: ByteBuffer?, reply: BinaryMessenger.BinaryReply?) {
        message!!.flip()
        question = StandardMethodCodec.INSTANCE.decodeMethodCall(message)
        val answer = StandardMethodCodec.INSTANCE.encodeSuccessEnvelope("the answer")
        answer.flip()
        reply!!.reply(answer)
    }

    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
    ) = Unit
}

class MailLoginProvider : LoginProvider() {
    var engineStarts = 0
    var onStart: () -> Unit = {}

    override fun startEngine(context: Context) {
        engineStarts++
        onStart()
    }
}

/** This app is Kevin Email, and other apps ask it. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class LoginProviderTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val dart = FakeDart()
    private val dartChannel = MethodChannel(dart, "test")
    private lateinit var provider: MailLoginProvider

    @Before
    fun setUp() {
        install(context.packageName, android.os.Process.myUid(), "kevin key")
        provider = Robolectric.setupContentProvider(MailLoginProvider::class.java)
    }

    @After
    fun tearDown() {
        LenderLine.lenderGone(dartChannel)
        ShadowBinder.reset()
    }

    private fun install(packageName: String, uid: Int, key: String) {
        val app = PackageInfo()
        app.packageName = packageName
        @Suppress("DEPRECATION")
        app.signatures = arrayOf(Signature(key.toByteArray()))
        val packages = shadowOf(context.packageManager)
        packages.installPackage(app)
        packages.setPackagesForUid(uid, packageName)
    }

    private fun askAs(uid: Int, question: String = "borrow", extras: Bundle? = null): Bundle {
        val answer = CompletableFuture<Bundle>()
        val binderThread = Thread {
            ShadowBinder.setCallingUid(uid)
            try {
                answer.complete(provider.call(question, null, extras))
            } catch (refusal: Exception) {
                answer.completeExceptionally(refusal)
            }
        }
        binderThread.start()
        while (binderThread.isAlive) {
            shadowOf(Looper.getMainLooper()).idle()
            binderThread.join(5)
        }
        return answer.get(1, TimeUnit.SECONDS)
    }

    private fun assertRefused(uid: Int) {
        LenderLine.lenderReady(dartChannel)
        val failure = assertThrows(java.util.concurrent.ExecutionException::class.java) { askAs(uid) }
        assertTrue(failure.cause is SecurityException)
        assertNull(dart.question)
    }

    @Test
    fun answersAKevinAppWithTheSameKey() {
        install(CALENDAR, CALENDAR_UID, "kevin key")
        LenderLine.lenderReady(dartChannel)
        val extras = Bundle()
        extras.putString("refusedToken", "token-0")

        val answer = askAs(CALENDAR_UID, extras = extras)

        assertEquals("the answer", answer.getString("answer"))
        assertEquals("borrow", dart.question!!.argument("question"))
        assertEquals(CALENDAR, dart.question!!.argument("caller"))
        assertEquals("token-0", dart.question!!.argument("refusedToken"))
        assertEquals(0, provider.engineStarts)
    }

    @Test
    fun startsDartWhenItIsNotRunning() {
        install(CALENDAR, CALENDAR_UID, "kevin key")
        provider.onStart = { LenderLine.lenderReady(dartChannel) }

        assertEquals("the answer", askAs(CALENDAR_UID).getString("answer"))
        assertEquals(1, provider.engineStarts)
    }

    @Test
    fun dropsAQuestionThatNobodyWaitsForAnymore() {
        val lateAnswer = CompletableFuture<String?>()
        val askingThread = Thread {
            lateAnswer.complete(LenderLine.ask(mapOf("question" to "signOut"), secondsToWait = 1) {})
        }
        askingThread.start()
        while (askingThread.isAlive) {
            shadowOf(Looper.getMainLooper()).idle()
            askingThread.join(5)
        }
        shadowOf(Looper.getMainLooper()).idle()

        LenderLine.lenderReady(dartChannel)

        assertNull(lateAnswer.get(1, TimeUnit.SECONDS))
        assertNull(dart.question)
    }

    @Test
    fun refusesAKevinNameWithAnotherKey() {
        install(CALENDAR, CALENDAR_UID, "another key")
        assertRefused(CALENDAR_UID)
    }

    @Test
    fun refusesAnotherAppWithTheSameKey() {
        install("com.example.other", OTHER_UID, "kevin key")
        assertRefused(OTHER_UID)
    }

    @Test
    fun refusesACallerWithoutAnApp() {
        assertRefused(OTHER_UID)
    }

    @Test
    fun refusesAnUnknownQuestion() {
        install(CALENDAR, CALENDAR_UID, "kevin key")
        val failure = assertThrows(java.util.concurrent.ExecutionException::class.java) {
            askAs(CALENDAR_UID, question = "password")
        }
        assertTrue(failure.cause is IllegalArgumentException)
    }

    @Test
    fun doesNotAskAnAppWithAnotherKey() {
        install(MAIL, OTHER_UID, "another key")
        assertNull(OtherApps(context).ask(MAIL, "borrow", null))
    }

    @Test
    fun doesNotAskAnAppWithoutAProvider() {
        install(MAIL, OTHER_UID, "kevin key")
        assertNull(OtherApps(context).ask(MAIL, "borrow", null))
    }
}
