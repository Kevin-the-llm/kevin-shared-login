package io.github.kevin_the_llm.sharedloginexample

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.github.kevin_the_llm.sharedlogin.LoginProvider

/** The app's one Flutter engine, for the screen and for the other app's questions. */
object ExampleEngine {
    private var engine: FlutterEngine? = null

    fun get(context: Context): FlutterEngine {
        engine?.let { return it }
        val newEngine = FlutterEngine(context.applicationContext)
        newEngine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine = newEngine
        return newEngine
    }
}

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context) = ExampleEngine.get(context)
}

class ExampleLoginProvider : LoginProvider() {
    override fun startEngine(context: Context) {
        ExampleEngine.get(context)
    }
}
