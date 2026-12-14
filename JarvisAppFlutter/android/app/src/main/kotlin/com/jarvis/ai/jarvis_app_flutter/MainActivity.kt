package com.jarvis.ai.jarvis_app_flutter

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
 override fun onCreate(savedInstanceState: android.os.Bundle?) {
  super.onCreate(savedInstanceState)
  val intent=Intent(this,LocalBackendService::class.java)
  if(Build.VERSION.SDK_INT>=Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
 }
}