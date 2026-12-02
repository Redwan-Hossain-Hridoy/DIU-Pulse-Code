package com.redwanhridoy.diupulse

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * CR-25.5 – GitHub build only (android/app/build.gradle.kts adds this folder
 * when DISTRIBUTION is not "play"). Hands a downloaded and SHA-256-checked
 * APK from the app's private storage to Android's own installer; the person
 * confirms the installation there. Nothing is installed silently.
 */
object AppUpdater {
    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) activity.packageManager.canRequestPackageInstalls()
                else true
            )
            "openInstallSettings" -> {
                try {
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
                    } else {
                        Intent(Settings.ACTION_SECURITY_SETTINGS)
                    }
                    activity.startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("unavailable", e.message, null)
                }
            }
            "installApk" -> {
                try {
                    val updates = File(activity.filesDir, "updates").canonicalFile
                    val file = File(call.argument<String>("path") ?: "").canonicalFile
                    // Only files the app itself downloaded into its private folder.
                    if (file.parentFile != updates || !file.name.endsWith(".apk") || !file.exists()) {
                        result.success(false)
                        return
                    }
                    val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
                    val intent = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    activity.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "playUpdate" -> result.success(false)
            else -> result.notImplemented()
        }
    }
}
