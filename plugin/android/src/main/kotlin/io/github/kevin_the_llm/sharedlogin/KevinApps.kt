package io.github.kevin_the_llm.sharedlogin

import android.content.Context
import android.content.pm.PackageManager

/** The apps that share a login. The same list is in AndroidManifest.xml. */
internal val KEVIN_APPS = setOf(
    "io.github.kevin_the_llm.kevin",
    "io.github.kevin_the_llm.kevinmail",
    "io.github.kevin_the_llm.kevincalendar",
    "io.github.kevin_the_llm.kevintexts",
    "io.github.kevin_the_llm.kevintasks",
    "io.github.kevin_the_llm.kevinmaps",
)

/** The address of an app's [LoginProvider]. */
internal fun loginAuthority(packageName: String) = "$packageName.login"

/** True when [packageName] is a Kevin app signed with the same key as this one. */
internal fun isTrustedKevinApp(context: Context, packageName: String): Boolean {
    if (packageName !in KEVIN_APPS) return false
    val signatures = context.packageManager.checkSignatures(context.packageName, packageName)
    return signatures == PackageManager.SIGNATURE_MATCH
}

/** The trusted Kevin app that runs as [uid], or null for any other caller. */
internal fun trustedKevinAppWithUid(context: Context, uid: Int): String? {
    val packageNames = context.packageManager.getPackagesForUid(uid) ?: return null
    return packageNames.firstOrNull { isTrustedKevinApp(context, it) }
}
