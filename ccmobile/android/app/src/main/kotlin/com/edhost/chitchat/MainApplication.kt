package com.edhost.chitchat

import android.app.Application
import android.os.Bundle
import android.util.Log
import com.hiennv.flutter_callkit_incoming.CallkitEventCallback
import com.hiennv.flutter_callkit_incoming.FlutterCallkitIncomingPlugin

private const val TAG = "ChitChatApp"

/**
 * Required by flutter_callkit_incoming so ACCEPT / DECLINE / END events are
 * delivered even when the app is killed (lock screen → native call UI).
 *
 * The plugin's CallkitEventCallback.CallEvent enum has exactly three values:
 *   ACCEPT, DECLINE, END
 *
 * Flutter event listeners in call_controller.dart handle the same events when
 * the engine is running; this callback is the safety net for the
 * background / killed state.
 */
class MainApplication : Application() {

    private val callkitCallback = object : CallkitEventCallback {
        override fun onCallEvent(event: CallkitEventCallback.CallEvent, callData: Bundle) {
            when (event) {
                CallkitEventCallback.CallEvent.ACCEPT -> {
                    // The Flutter engine will pick up `activeCalls()` once it starts.
                    Log.d(TAG, "callkit: ACCEPT (native, engine not yet running)")
                }
                CallkitEventCallback.CallEvent.DECLINE -> {
                    Log.d(TAG, "callkit: DECLINE (native)")
                    // The functions backend marks the call missed via RTDB presence;
                    // no REST call is needed from here.
                }
                CallkitEventCallback.CallEvent.END -> {
                    Log.d(TAG, "callkit: END (native)")
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        FlutterCallkitIncomingPlugin.registerEventCallback(callkitCallback)
    }
}
