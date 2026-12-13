package com.posecam.app

import android.content.pm.PackageManager
import android.os.Build
import com.posecam.app.camera.CameraPlugin
import com.posecam.app.media.GalleryPlugin
import com.posecam.app.media.ReferencePlugin
import com.posecam.app.pose.PosePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(CameraPlugin())
        flutterEngine.plugins.add(ReferencePlugin())
        flutterEngine.plugins.add(GalleryPlugin())
        flutterEngine.plugins.add(PosePlugin())

        // App/version info for the About screen (read locally, never sent anywhere).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "posecam/app").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val pkg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()))
                    } else {
                        @Suppress("DEPRECATION")
                        packageManager.getPackageInfo(packageName, PackageManager.GET_PERMISSIONS)
                    }
                    val requested = pkg.requestedPermissions?.toList() ?: emptyList()
                    result.success(
                        mapOf(
                            "versionName" to pkg.versionName,
                            "versionCode" to pkg.longVersionCode,
                            "androidSdk" to Build.VERSION.SDK_INT,
                            "permissions" to requested.filter { it.startsWith("android.permission.") },
                        ),
                    )
                }
                else -> result.notImplemented()
            }
        }
    }
}
