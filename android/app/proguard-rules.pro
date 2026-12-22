# Minimal release R8/ProGuard rules for Live Assistant.
#
# Plugin consumer rules are merged automatically by Gradle:
# - flutter_webrtc-1.8.0 ships `consumerProguardFiles 'proguard-rules.pro'`
#   preserving `com.cloudwebrtc.webrtc.**`, `org.webrtc.**`, and `org.jni_zero.**`
#   (and silencing unreachable `org.jni_zero.JniZeroJni`).
#
# Intentionally avoid broad `-keep` rules here so R8 can shrink and optimize
# unused Java/Kotlin bytecode across the app and dependencies.
