# flutter_callkit_incoming: keep all plugin classes so the native call UI
# and its event callbacks survive release-build obfuscation.
-keep class com.hiennv.flutter_callkit_incoming.** { *; }

# FaceAISDK (face_recognition_flutter): the .aar ships pre-obfuscated, but
# keep the JNI entry points that Flutter calls via reflection.
-keep class com.faceAI.** { *; }

# Firebase / FlutterFire: already covered by the google-services plugin, but
# listed here as a safety net.
-keep class com.google.firebase.** { *; }
-keep class io.flutter.** { *; }
