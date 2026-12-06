# Rules for the debug build that R8 shrinks with -PmapigradeHarnessMinify=true.
# They are the rules that Flutter's Gradle plugin adds to a release build
# (flutter_proguard_rules.pro), which it doesn't add to a debug build.
#
# Add no rule for a class of mapigrade: the build tests the package's own
# consumer-rules.pro.
-dontwarn io.flutter.plugin.**
-dontwarn android.**
-if class * implements io.flutter.embedding.engine.plugins.FlutterPlugin
-keep,allowshrinking,allowobfuscation class <1>
