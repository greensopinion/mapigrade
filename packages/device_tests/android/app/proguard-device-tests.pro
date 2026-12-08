# The instrumentation APK calls these classes, which R8 can't see while it
# shrinks the application. Add no rule for a class of mapigrade: the tests run
# with the package's own consumer-rules.pro.
-keep class androidx.test.** { *; }
-keep class dev.flutter.plugins.integration_test.** { *; }
-keep class junit.** { *; }
-keep class org.junit.** { *; }
-keep class org.hamcrest.** { *; }
-keep class com.greensopinion.mapigrade_device_tests.MainActivity { *; }
-dontwarn androidx.test.**
-dontwarn org.junit.**
-dontwarn org.hamcrest.**
