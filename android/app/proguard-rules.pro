# Optional ML Kit script recognizers referenced by google_mlkit_text_recognition
# but not bundled because NavBuilding uses Latin script only.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Keep ML Kit Text Recognition, Vision, and Component Discovery classes intact under R8
# so on-device OCR works identically in release builds.
-keep class com.google.mlkit.** { *; }
-keep class com.google_mlkit_text_recognition.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_bundled_common.** { *; }
-keep class com.google.android.libraries.vision.** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keepclassmembers class * {
    @com.google.android.apps.common.proguard.UsedByNative *;
    @com.google.android.gms.common.annotation.KeepName *;
}

# Keep ARAHIN native Kotlin platform channel bridges intact under R8 release builds.
-keep class com.fauzan.navbuilding.** { *; }
