package io.github.kevin_the_llm.signin

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.github.kevin_the_llm.sharedlogin.LoginProvider

/**
 * The app's one Flutter engine, so there is one login in memory. It runs Dart's
 * main(), also when there is no screen. Use it on the main thread only.
 */
object KevinEngine {
    private var engine: FlutterEngine? = null

    fun get(context: Context): FlutterEngine {
        engine?.let { return it }
        val newEngine = FlutterEngine(context.applicationContext)
        newEngine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine = newEngine
        return newEngine
    }
}

/** The screen. An app's MainActivity extends it, to use the one engine. */
open class KevinActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = KevinEngine.get(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false
}

/** Lets the other Kevin apps on this phone use this app's login. */
class KevinLoginProvider : LoginProvider() {
    override fun startEngine(context: Context) {
        KevinEngine.get(context)
    }
}
