# ML Kit pose detection brings in WorkManager 2.7 (used by ML Kit's acceleration service).
# Its Room database is created by reflection (WorkDatabase_Impl), and that old version ships
# no keep rule that current R8 honours, so R8 removed it and release builds crashed on start.
-keep class * extends androidx.room.RoomDatabase { <init>(); }

# ML Kit finds its components by class name (Firebase-style component registrars), which R8's
# renaming breaks: in release builds pose detection failed with a NullPointerException inside
# ML Kit's initialisation. Keep ML Kit, its internal vision code and the component registry.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
