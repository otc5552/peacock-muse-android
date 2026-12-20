package com.peacockai.muse

import android.accessibilityservice.AccessibilityService
import android.app.*
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.*
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.*
import android.provider.*
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import android.view.accessibility.AccessibilityEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

// NOTE: All native classes live in this single file on purpose: the CI
// workflow regenerates the android/ folder and restores only the manifest
// and MainActivity.kt, so extra .kt / res/xml files would be lost.

private fun prefs(ctx: Context) = ctx.getSharedPreferences("peacock_native", Context.MODE_PRIVATE)

private fun appendJson(ctx: Context, key: String, obj: JSONObject, cap: Int) {
    val p = prefs(ctx)
    val arr = try { JSONArray(p.getString(key, "[]")) } catch (e: Exception) { JSONArray() }
    arr.put(obj)
    while (arr.length() > cap) arr.remove(0)
    p.edit().putString(key, arr.toString()).apply()
}

class PeacockAccessibilityService : AccessibilityService() {
    companion object { var instance: PeacockAccessibilityService? = null }
    override fun onServiceConnected() { instance = this }
    override fun onDestroy() { if (instance === this) instance = null; super.onDestroy() }
    override fun onInterrupt() {}
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val text = event.text?.joinToString(" ")?.take(200) ?: ""
        appendJson(this, "a11y_events", JSONObject()
            .put("pkg", event.packageName?.toString() ?: "")
            .put("type", event.eventType)
            .put("text", text)
            .put("at", System.currentTimeMillis()), 50)
    }
}

class PeacockNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val ex = sbn.notification.extras
        appendJson(this, "notifications", JSONObject()
            .put("pkg", sbn.packageName)
            .put("title", ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: "")
            .put("text", ex.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: "")
            .put("at", sbn.postTime), 50)
    }
}

class PeacockDeviceAdminReceiver : DeviceAdminReceiver()

class PeacockForegroundService : Service() {
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("peacock_agent", "بيكوك ميوز", NotificationManager.IMPORTANCE_LOW))
        }
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = Notification.Builder(this, "peacock_agent")
            .setContentTitle("بيكوك ميوز شغال 🦚")
            .setContentText("وكيل الخلفية نشط — اضغط للفتح")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(open).setOngoing(true).build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(42, n, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        else startForeground(42, n)
        return START_STICKY
    }
}

class PeacockBootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent?) {
        if (prefs(ctx).getBoolean("agent_autostart", false)) {
            try {
                val i = Intent(ctx, PeacockForegroundService::class.java)
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            } catch (e: Exception) { /* Android may block FGS from boot; user can start manually */ }
        }
    }
}

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var voiceResult: MethodChannel.Result? = null
    private var sharedText: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShare(intent)
        tts = TextToSpeech(this) { status ->
            if (status == TextToSpeech.SUCCESS) {
                val r = tts?.setLanguage(Locale("ar"))
                if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED)
                    tts?.setLanguage(Locale.getDefault())
            }
        }
    }

    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); handleShare(intent) }

    private fun handleShare(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true) {
            sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 777) {
            val text = if (resultCode == RESULT_OK)
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            voiceResult?.success(text); voiceResult = null
        }
    }

    private fun isInstalled(pkg: String) = try { packageManager.getPackageInfo(pkg, 0); true }
        catch (e: PackageManager.NameNotFoundException) { false }

    private fun query(uri: Uri, cols: Array<String>, sort: String?, limit: Int, filter: String? = null): String {
        val arr = JSONArray()
        try {
            contentResolver.query(uri, cols, null, null, sort)?.use { c: Cursor ->
                while (c.moveToNext() && arr.length() < limit) {
                    val o = JSONObject()
                    for (col in cols) {
                        val i = c.getColumnIndex(col)
                        if (i >= 0) o.put(col, try { c.getString(i) ?: "" } catch (e: Exception) { "" })
                    }
                    if (filter.isNullOrEmpty() || o.toString().contains(filter, true)) arr.put(o)
                }
            }
        } catch (e: SecurityException) { return "PERMISSION_DENIED: ${e.message}" }
        catch (e: Exception) { return "ERROR: ${e.message}" }
        return arr.toString(1)
    }

    private fun openSettings(action: String): Boolean = try {
        startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    } catch (e: Exception) { false }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peacock/platform")
            .setMethodCallHandler { call, result ->
                try {
                when (call.method) {
                    "isAppInstalled" -> result.success(isInstalled(call.argument<String>("package") ?: ""))
                    "launchApp" -> {
                        val i = packageManager.getLaunchIntentForPackage(call.argument<String>("package") ?: "")
                        if (i != null) { startActivity(i); result.success(true) } else result.success(false)
                    }
                    "openUrl" -> result.success(try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")))); true
                    } catch (e: Exception) { false })
                    "runTermuxCommand" -> result.success(runTermuxCommand(call.argument<String>("command") ?: ""))
                    "getSharedText" -> { result.success(sharedText); sharedText = null }
                    "voiceInput" -> {
                        voiceResult = result
                        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ar-EG")
                            putExtra(RecognizerIntent.EXTRA_PROMPT, "اتكلم يا جلبي…")
                        }
                        try { startActivityForResult(i, 777) }
                        catch (e: Exception) { voiceResult = null; result.success(null) }
                    }
                    "speak" -> { tts?.speak(call.argument<String>("text") ?: "", TextToSpeech.QUEUE_FLUSH, null, "peacock"); result.success(true) }
                    "stopSpeak" -> { tts?.stop(); result.success(true) }
                    "smsList" -> result.success(query(Uri.parse("content://sms/inbox"),
                        arrayOf("address", "body", "date"), "date DESC", call.argument<Int>("limit") ?: 20))
                    "contactsSearch" -> result.success(query(ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                        arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER),
                        null, 30, call.argument<String>("query")))
                    "calendarList" -> result.success(query(CalendarContract.Events.CONTENT_URI,
                        arrayOf(CalendarContract.Events.TITLE, CalendarContract.Events.DTSTART, CalendarContract.Events.DTEND, CalendarContract.Events.EVENT_LOCATION),
                        CalendarContract.Events.DTSTART + " ASC", 30))
                    "callLog" -> result.success(query(CallLog.Calls.CONTENT_URI,
                        arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.CACHED_NAME, CallLog.Calls.TYPE, CallLog.Calls.DATE, CallLog.Calls.DURATION),
                        CallLog.Calls.DATE + " DESC", call.argument<Int>("limit") ?: 20))
                    "notificationsList" -> result.success(prefs(this).getString("notifications", "[]"))
                    "a11yEvents" -> result.success(prefs(this).getString("a11y_events", "[]"))
                    "a11yRunning" -> result.success(PeacockAccessibilityService.instance != null)
                    "a11yAction" -> {
                        val svc = PeacockAccessibilityService.instance
                        val action = when (call.argument<String>("action")) {
                            "back" -> AccessibilityService.GLOBAL_ACTION_BACK
                            "home" -> AccessibilityService.GLOBAL_ACTION_HOME
                            "recents" -> AccessibilityService.GLOBAL_ACTION_RECENTS
                            "notifications" -> AccessibilityService.GLOBAL_ACTION_NOTIFICATIONS
                            "quick_settings" -> AccessibilityService.GLOBAL_ACTION_QUICK_SETTINGS
                            "lock" -> if (Build.VERSION.SDK_INT >= 28) AccessibilityService.GLOBAL_ACTION_LOCK_SCREEN else -1
                            else -> -1
                        }
                        result.success(svc != null && action >= 0 && svc.performGlobalAction(action))
                    }
                    "openA11ySettings" -> result.success(openSettings(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    "openNotificationListenerSettings" -> result.success(openSettings(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    "requestDeviceAdmin" -> result.success(try {
                        val comp = ComponentName(this, PeacockDeviceAdminReceiver::class.java)
                        startActivity(Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                            .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, comp)
                            .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "بيكوك ميوز: قفل الجهاز عند طلبك فقط"))
                        true
                    } catch (e: Exception) { false })
                    "deviceAdminActive" -> {
                        val dpm = getSystemService(DevicePolicyManager::class.java)
                        result.success(dpm.isAdminActive(ComponentName(this, PeacockDeviceAdminReceiver::class.java)))
                    }
                    "lockDevice" -> result.success(try {
                        getSystemService(DevicePolicyManager::class.java).lockNow(); true
                    } catch (e: Exception) { false })
                    "startAgentService" -> {
                        prefs(this).edit().putBoolean("agent_autostart", true).apply()
                        val i = Intent(this, PeacockForegroundService::class.java)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    }
                    "stopAgentService" -> {
                        prefs(this).edit().putBoolean("agent_autostart", false).apply()
                        stopService(Intent(this, PeacockForegroundService::class.java)); result.success(true)
                    }
                    "deviceInfo" -> result.success(JSONObject()
                        .put("model", Build.MODEL).put("manufacturer", Build.MANUFACTURER)
                        .put("android", Build.VERSION.RELEASE).put("sdk", Build.VERSION.SDK_INT)
                        .put("battery", (getSystemService(BATTERY_SERVICE) as BatteryManager)
                            .getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)).toString(1))
                    else -> result.notImplemented()
                }
                } catch (e: Exception) { result.error("NATIVE_ERROR", e.message, null) }
            }
    }

    private fun runTermuxCommand(command: String): Boolean {
        if (!isInstalled("com.termux")) return false
        return try {
            val intent = Intent().apply {
                setClassName("com.termux", "com.termux.app.RunCommandService")
                action = "com.termux.RUN_COMMAND"
                putExtra("com.termux.RUN_COMMAND_PATH", "/data/data/com.termux/files/usr/bin/sh")
                putExtra("com.termux.RUN_COMMAND_ARGUMENTS", arrayOf("-c", command))
                putExtra("com.termux.RUN_COMMAND_WORKDIR", "/data/data/com.termux/files/home")
                putExtra("com.termux.RUN_COMMAND_BACKGROUND", false)
                putExtra("com.termux.RUN_COMMAND_SESSION_ACTION", "0")
            }
            startService(intent); true
        } catch (e: Exception) { false }
    }
}
