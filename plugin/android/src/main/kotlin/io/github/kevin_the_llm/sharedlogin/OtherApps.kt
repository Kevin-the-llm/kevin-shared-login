package io.github.kevin_the_llm.sharedlogin

import android.content.Context
import android.os.Bundle
import android.os.RemoteException

/** The app is there, but it gave no answer. */
internal class NoAnswer : Exception()

/** Asks the other Kevin apps. */
internal class OtherApps(private val context: Context) {
    /**
     * Asks one app and waits for its answer, as JSON. Null when the app isn't
     * installed, can't share a login yet, or isn't signed with the same key.
     */
    fun ask(packageName: String, question: String, refusedToken: String?): String? {
        if (packageName == context.packageName) return null
        if (!isTrustedKevinApp(context, packageName)) return null
        if (!hasLoginProvider(packageName)) return null

        val extras = Bundle()
        extras.putString(REFUSED_TOKEN, refusedToken)
        val answer = try {
            call(packageName, question, extras)
        } catch (appStopped: RemoteException) {
            throw NoAnswer()
        }
        return answer?.getString(ANSWER) ?: throw NoAnswer()
    }

    /** Another app could claim this address, so its owner has to be the right one. */
    private fun hasLoginProvider(packageName: String): Boolean {
        val authority = loginAuthority(packageName)
        val provider = context.packageManager.resolveContentProvider(authority, 0)
        return provider?.packageName == packageName
    }

    private fun call(packageName: String, question: String, extras: Bundle): Bundle? {
        // "Unstable": with the plain client, a crash there would end this app too.
        val client = context.contentResolver
            .acquireUnstableContentProviderClient(loginAuthority(packageName))
            ?: throw NoAnswer()
        return client.use { it.call(question, null, extras) }
    }
}
