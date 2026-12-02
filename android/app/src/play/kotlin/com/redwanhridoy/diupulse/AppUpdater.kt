package com.redwanhridoy.diupulse

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * CR-25.7 – Play build only. Google Play's in-app update: flexible for
 * "Update available", immediate for "Update required". There is no download
 * code and no install permission in this build (Google Play's Device and
 * Network Abuse policy).
 */
object AppUpdater {
    private const val REQUEST_CODE = 4711

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "playUpdate" -> {
                val immediate = call.argument<Boolean>("immediate") ?: false
                val type = if (immediate) AppUpdateType.IMMEDIATE else AppUpdateType.FLEXIBLE
                val manager = AppUpdateManagerFactory.create(activity)
                manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        val available = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE ||
                            info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS
                        if (!available || !info.isUpdateTypeAllowed(type)) {
                            result.success(false)
                            return@addOnSuccessListener
                        }
                        if (type == AppUpdateType.FLEXIBLE) {
                            lateinit var listener: InstallStateUpdatedListener
                            listener = InstallStateUpdatedListener { state ->
                                if (state.installStatus() == InstallStatus.DOWNLOADED) {
                                    manager.unregisterListener(listener)
                                    manager.completeUpdate()
                                }
                            }
                            manager.registerListener(listener)
                        }
                        val started = try {
                            manager.startUpdateFlowForResult(
                                info, activity, AppUpdateOptions.newBuilder(type).build(), REQUEST_CODE
                            )
                        } catch (e: Exception) {
                            false
                        }
                        result.success(started)
                    }
                    .addOnFailureListener { result.success(false) }
            }
            "canInstall", "installApk" -> result.success(false)
            "openInstallSettings" -> result.success(null)
            else -> result.notImplemented()
        }
    }
}
