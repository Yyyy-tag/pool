# Keep app entrypoint and native MethodChannel host
-keep class cn.edu.hbwe.hbwe_jwxt.MainActivity { *; }
-keep class androidx.core.content.FileProvider { *; }

# Keep Flutter engine JNI entrypoints without blocking plugin/Tink tree-shaking
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.engine.FlutterJNI { *; }
-keep class io.flutter.embedding.engine.mutatorsstack.** { *; }

# Optional Play Core deferred-components classes referenced by Flutter embedding
-dontwarn com.google.android.play.core.**
-dontwarn javax.annotation.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.joda.time.**
