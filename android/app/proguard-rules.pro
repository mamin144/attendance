# Flutter
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.**

# Firebase - Keep all Firebase classes
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-keep class com.google.android.gms.common.internal.safeparcel.SafeParcelable { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# Firestore
-keep class com.google.firestore.** { *; }
-keep interface com.google.firestore.** { *; }
-dontwarn com.google.firestore.**

# Dart reflection (needed for Flutter and Blocs)
-keep class dart.** { *; }
-dontwarn dart.**
-keep class io.flutter.view.** { *; }

# Keep model classes and serialization
-keep class com.example.attendance.** { *; }
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# Generic configuration for Google Play services
-keep public class com.google.android.gms.* { public *; }
-keep public interface com.google.android.gms.* { public *; }
-dontwarn com.google.android.gms.**

# Keep enum classes
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Keep native methods
-keepclasseswithmembernames class * {
    native <methods>;
}

# Keep camera plugin
-keep class io.flutter.plugins.camera.** { *; }
-dontwarn io.flutter.plugins.camera.**

# Keep image picker
-keep class io.flutter.plugins.imagepicker.** { *; }
-dontwarn io.flutter.plugins.imagepicker.**

# ONNX Runtime: the native library finds these classes by name over JNI,
# so R8 must not rename or strip them (renaming crashes on first use).
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**

# ML Kit face detection (camera frames go through these).
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
