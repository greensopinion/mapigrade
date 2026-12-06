# Native code creates MapSurface and calls its methods through JNI, which R8
# can't see. The rule keeps every member and states no signature: a rule with
# a signature keeps nothing once the method's signature changes.
-keep class com.greensopinion.mapigrade.MapSurface { *; }
-keepclasseswithmembernames class com.greensopinion.mapigrade.** {
    native <methods>;
}
