package com.posecam.app

import com.posecam.app.camera.CameraPlugin
import com.posecam.app.media.GalleryPlugin
import com.posecam.app.media.ReferencePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(CameraPlugin())
        flutterEngine.plugins.add(ReferencePlugin())
        flutterEngine.plugins.add(GalleryPlugin())
    }
}
