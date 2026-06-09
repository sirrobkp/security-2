package com.example.securevision_flutter

import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val SOS_CHANNEL = "com.securevision/sos"
    private var sosMethodChannel: MethodChannel? = null
    
    // Volume button tracking
    private var volumePressCount = 0
    private var lastVolumePressTime = 0L
    private val volumePressTimeout = 1500L // 1.5 second window
    
    // Separate tracking for SOS (3 presses) and Mute (2 presses)
    private var isSosListening = false
    private var lastProcessedPressCount = 0
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
    
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        sosMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOS_CHANNEL)
        
        sosMethodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "startSosListener" -> {
                    startSosListener(result)
                }
                "stopSosListener" -> {
                    stopSosListener(result)
                }
                else -> result.notImplemented()
            }
        }
    }
    
    private fun startSosListener(result: MethodChannel.Result) {
        isSosListening = true
        volumePressCount = 0
        lastVolumePressTime = 0
        lastProcessedPressCount = 0
        Log.d("MainActivity", "🆘 SOS/Mute Listener started")
        result.success(true)
    }
    
    private fun stopSosListener(result: MethodChannel.Result) {
        isSosListening = false
        volumePressCount = 0
        Log.d("MainActivity", "🆘 SOS/Mute Listener stopped")
        result.success(true)
    }
    
    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (isSosListening && (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            val currentTime = System.currentTimeMillis()
            
            // Reset count if timeout exceeded
            if (currentTime - lastVolumePressTime > volumePressTimeout) {
                volumePressCount = 0
                lastProcessedPressCount = 0
            }
            
            volumePressCount++
            lastVolumePressTime = currentTime
            
            Log.d("MainActivity", "🔊 Volume button pressed: $volumePressCount")
            
            // Check for 2 presses (Mute/Unmute Alarm)
            if (volumePressCount == 2 && lastProcessedPressCount != 2) {
                lastProcessedPressCount = 2
                Log.d("MainActivity", "🔇 2 presses detected - TOGGLE ALARM MUTE")
                sosMethodChannel?.invokeMethod("onMuteToggle", null)
                
                // Reset after handling to prevent SOS from also triggering
                android.os.Handler(mainLooper).postDelayed({
                    if (volumePressCount == 2) {
                        volumePressCount = 0
                        lastProcessedPressCount = 0
                    }
                }, 500)
                return true
            }
            
            // Check for 3 presses (SOS)
            if (volumePressCount >= 3 && lastProcessedPressCount != 3) {
                lastProcessedPressCount = 3
                Log.d("MainActivity", "🆘🆘🆘 3 presses detected - SOS TRIGGERED!")
                sosMethodChannel?.invokeMethod("onSosTriggered", null)
                
                // Reset after handling
                android.os.Handler(mainLooper).postDelayed({
                    volumePressCount = 0
                    lastProcessedPressCount = 0
                }, 500)
                return true
            }
            
            // Auto-reset after timeout
            android.os.Handler(mainLooper).postDelayed({
                if (System.currentTimeMillis() - lastVolumePressTime > volumePressTimeout) {
                    volumePressCount = 0
                    lastProcessedPressCount = 0
                }
            }, volumePressTimeout)
            
            return true // Consume the event
        }
        
        return super.onKeyDown(keyCode, event)
    }
    
    override fun onResume() {
        super.onResume()
        if (isSosListening) {
            Log.d("MainActivity", "🆘 App resumed, SOS/Mute listening active")
        }
    }
    
    override fun onPause() {
        super.onPause()
        Log.d("MainActivity", "🆘 App paused, SOS/Mute listening continues")
    }
}