package com.jarvis.ai.jarvis_app_flutter

import android.app.*
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.net.ServerSocket
import java.net.Socket
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/** Bundled loopback API: runs inside the APK; Termux is not required. */
class LocalBackendService : Service() {
 @Volatile private var running=false
 private var server:ServerSocket?=null
 private val pool=Executors.newCachedThreadPool()
 private val prefs by lazy { getSharedPreferences("jarvis_embedded", MODE_PRIVATE) }
 override fun onCreate(){ super.onCreate(); foreground(); startServer() }
 private fun foreground(){
  val id="jarvis_embedded"
  if(Build.VERSION.SDK_INT>=26) getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel(id,"JARVIS local service",NotificationManager.IMPORTANCE_LOW))
  val n=if(Build.VERSION.SDK_INT>=26) Notification.Builder(this,id) else @Suppress("DEPRECATION") Notification.Builder(this)
  startForeground(7412,n.setContentTitle("JARVIS is running").setContentText("Private on-device assistant").setSmallIcon(android.R.drawable.ic_dialog_info).setOngoing(true).build())
 }
 private fun startServer(){ if(running)return; running=true; pool.execute { try {
  server=ServerSocket(8765,32,java.net.InetAddress.getByName("127.0.0.1"))
  while(running){ val s=server?.accept()?:break; pool.execute{try{handle(s)}catch(e:Exception){Log.e("JarvisLocalBackend","request handler failed",e);try{s.close()}catch(_:Exception){}}} }
 }catch(_:Exception){running=false} } }
 private fun handle(s:Socket){ s.use { sock ->
  sock.soTimeout=10000
  // Read headers and body from the same raw stream. A BufferedReader can
  // prefetch POST bytes while reading headers, making the body disappear.
  val input=sock.getInputStream()
  val first=readHttpLine(input)?:return; val p=first.split(" "); if(p.size<2)return
  val method=p[0]; val path=p[1].substringBefore("?"); var len=0
  while(true){val line=readHttpLine(input)?:break;if(line.isEmpty())break;Log.i("JarvisLocalBackend","request header: $line");if(line.startsWith("Content-Length:",true))len=line.substringAfter(":").trim().toIntOrNull()?:0}
  if(len>8192){send(sock,413,JSONObject().put("detail","Request too large"));return}
  val body=ByteArray(len.coerceAtLeast(0));var off=0
  while(off<body.size){val n=input.read(body,off,body.size-off);if(n<=0)break;off+=n}
  Log.i("JarvisLocalBackend","request method=$method path=$path contentLength=$len bytesRead=$off")
  val req=if(method=="POST"&&path=="/command"){try{JSONObject(String(body,0,off,Charsets.UTF_8))}catch(e:Exception){Log.e("JarvisLocalBackend","invalid command JSON; contentLength=$len bytesRead=$off",e);send(sock,400,JSONObject().put("detail","Invalid or empty JSON request body"));return}}else JSONObject()
  when {
   method=="OPTIONS" -> send(sock,200,JSONObject().put("ok",true))
   method=="GET"&&path=="/healthz" -> send(sock,200,JSONObject().put("status","ok").put("service","jarvis-embedded-android"))
   method=="GET"&&path=="/diagnostic" -> send(sock,200,JSONObject().put("status","online").put("runtime","android-embedded").put("database","shared-preferences").put("forex","paper_only").put("external_actions","disabled").put("model","rules-only"))
   method=="GET"&&path=="/conversation" -> send(sock,200,JSONObject().put("messages",JSONArray(prefs.getString("history","[]"))))
   method=="POST"&&path=="/command" -> {
    val q=req.optString("command").trim()
    if(q.isEmpty()||q.length>4000){send(sock,422,JSONObject().put("detail","Command must be 1-4000 characters"));return}
    val answer=reply(q);history("user",q);history("assistant",answer)
    send(sock,200,JSONObject().put("response",answer).put("runtime","android-embedded"))
   }
   else -> send(sock,404,JSONObject().put("detail","Not found"))
  }
 } }
 private fun readHttpLine(input:java.io.InputStream):String? {
  val bytes=java.io.ByteArrayOutputStream()
  while(true){
   val b=input.read()
   if(b<0)return if(bytes.size()==0)null else String(bytes.toByteArray(),Charsets.US_ASCII)
   if(b==10)break
   if(b!=13)bytes.write(b)
  }
  return String(bytes.toByteArray(),Charsets.US_ASCII)
 }
 private fun history(role:String,text:String){val a=JSONArray(prefs.getString("history","[]"));a.put(JSONObject().put("role",role).put("content",text).put("created_at",System.currentTimeMillis()));while(a.length()>100)a.remove(0);prefs.edit().putString("history",a.toString()).apply()}
 private fun reply(q:String):String{
  val l=q.lowercase(Locale.ROOT)
  if(Regex("^(hi|hello|hey|good morning|good afternoon|good evening)\\b").containsMatchIn(l)){val h=java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY);return (if(h<12)"Good morning" else if(h<17)"Good afternoon" else "Good evening")+". JARVIS is running directly on your Android device. How can I help?"}
  if(l=="time"||l.contains("what time"))return "Device time: "+SimpleDateFormat("hh:mm a",Locale.getDefault()).format(Date())
  if(l=="today"||l.contains("what day")||l.contains("date"))return "Today is "+SimpleDateFormat("EEEE, MMMM d, yyyy",Locale.getDefault()).format(Date())
  if(l.startsWith("remember ")||l.startsWith("note ")||l.startsWith("save note ")){val note=q.replace(Regex("^(remember|note|save note)[: ]+",RegexOption.IGNORE_CASE),"");val a=JSONArray(prefs.getString("notes","[]"));a.put(note);prefs.edit().putString("notes",a.toString()).apply();return "Saved locally on this device."}
  if(l=="show notes"||l=="list notes"||l=="my notes"){val a=JSONArray(prefs.getString("notes","[]"));return if(a.length()==0)"No local notes saved yet." else (0 until a.length()).joinToString("\\n"){"${it+1}. ${a.optString(it)}"}}
  if(l.startsWith("clear notes")||l.startsWith("delete all notes")){prefs.edit().remove("notes").apply();return "Local notes cleared."}
  val m=Regex("^\\s*(-?\\d+(?:\\.\\d+)?)\\s*([+*/-])\\s*(-?\\d+(?:\\.\\d+)?)\\s*[?=]?\\s*$").matchEntire(q)
  if(m!=null){val a=m.groupValues[1].toDouble();val b=m.groupValues[3].toDouble();val v=when(m.groupValues[2]){"+"->a+b;"-"->a-b;"*"->a*b;"/"->if(b!=0.0)a/b else return "Division by zero is undefined.";else->0.0};return "The answer is ${if(v%1.0==0.0)v.toLong() else v}."}
  if(Regex("\\b(forex|trade|trading|payment|transfer money|execute|shutdown|reboot)\\b").containsMatchIn(l))return "No financial or device action was taken. Live trading and external actions are disabled; Forex remains paper-only."
  return "JARVIS embedded mode is online. I can handle notes, date/time and calculations locally. Open-ended AI requires an optional local language model; no cloud API is needed for these built-in functions."
 }
 private fun send(s:Socket,code:Int,obj:JSONObject){val b=obj.toString().toByteArray();val reason=if(code==200)"OK" else if(code==404)"Not Found" else "Request Error";val h="HTTP/1.1 $code $reason\r\nContent-Type: application/json\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Headers: Content-Type, Authorization\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nContent-Length: ${b.size}\r\nConnection: close\r\n\r\n";s.getOutputStream().apply{write(h.toByteArray());write(b);flush()}}
 override fun onDestroy(){running=false;try{server?.close()}catch(_:Exception){};pool.shutdownNow();super.onDestroy()}
 override fun onBind(intent:Intent?):IBinder?=null
}