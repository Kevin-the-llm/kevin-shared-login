package io.github.kevin_the_llm.sharedlogin

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle

/** The three things one Kevin app may ask another. */
internal val LOGIN_QUESTIONS = setOf("borrow", "waitingChanges", "signOut")

internal const val REFUSED_TOKEN = "refusedToken"
internal const val ANSWER = "answer"

/**
 * Answers the other Kevin apps, and refuses everyone else. Each app declares its
 * own subclass in its manifest, exported, at "<application id>.login".
 */
abstract class LoginProvider : ContentProvider() {
    /**
     * Starts the Dart code that calls SharedLogin.startLending, when it isn't
     * running yet. Runs on the main thread.
     */
    protected abstract fun startEngine(context: Context)

    /** The answer is JSON from Dart. An empty Bundle means that Dart gave none. */
    final override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        val context = requireNotNull(context)
        // Android checks no permission for call(), so this is the only check.
        val caller = trustedKevinAppWithUid(context, Binder.getCallingUid())
            ?: throw SecurityException("Only Kevin apps signed with the same key may ask")
        require(method in LOGIN_QUESTIONS) { "Unknown question" }

        val question = mapOf(
            "question" to method,
            "caller" to caller,
            REFUSED_TOKEN to extras?.getString(REFUSED_TOKEN),
        )
        val answer = LenderLine.ask(question) { startEngine(context) }
        val bundle = Bundle()
        if (answer != null) bundle.putString(ANSWER, answer)
        return bundle
    }

    final override fun onCreate() = true

    // There are no rows here: everything goes through call().
    final override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor? = null

    final override fun getType(uri: Uri): String? = null

    final override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    final override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0

    final override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<String>?,
    ) = 0
}
