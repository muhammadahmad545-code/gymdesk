package dev.basalt.mrgym

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import java.util.concurrent.atomic.AtomicInteger

/**
 * Sends one SMS from the phone's own SIM, automatically (no app to open), and reports whether
 * Android accepted every part of it. Long or Urdu messages are split into parts by Android.
 */
object SmsSender {
  private val counter = AtomicInteger(0)

  fun hasPermission(context: Context): Boolean =
    Build.VERSION.SDK_INT < 23 || context.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

  /** Phones with a mobile radio can send SMS; tablets and Wi-Fi-only devices cannot. */
  fun canSendSms(context: Context): Boolean =
    context.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)

  @Suppress("DEPRECATION")
  private fun manager(context: Context): SmsManager =
    if (Build.VERSION.SDK_INT >= 31) context.getSystemService(SmsManager::class.java) else SmsManager.getDefault()

  /** Calls [done] with null when sent, or a short reason when not. Times out after 60 seconds. */
  fun send(context: Context, phone: String, text: String, done: (String?) -> Unit) {
    if (!hasPermission(context)) return done("SMS permission is off")
    val app = context.applicationContext
    val parts = try {
      manager(app).divideMessage(text)
    } catch (e: Exception) {
      return done("Could not prepare the message")
    }
    val action = "${app.packageName}.SMS_SENT_${counter.incrementAndGet()}"
    var remaining = parts.size
    var failure: String? = null
    var finished = false
    val handler = Handler(Looper.getMainLooper())
    lateinit var receiver: BroadcastReceiver
    fun finish(reason: String?) {
      if (finished) return
      finished = true
      runCatching { app.unregisterReceiver(receiver) }
      done(reason)
    }
    receiver = object : BroadcastReceiver() {
      override fun onReceive(c: Context, intent: Intent) {
        if (resultCode != Activity.RESULT_OK && failure == null) {
          failure = when (resultCode) {
            SmsManager.RESULT_ERROR_NO_SERVICE -> "No mobile signal"
            SmsManager.RESULT_ERROR_RADIO_OFF -> "Airplane mode is on"
            SmsManager.RESULT_ERROR_NULL_PDU, SmsManager.RESULT_ERROR_GENERIC_FAILURE -> "The SIM could not send it"
            else -> "Not sent (error $resultCode)"
          }
        }
        remaining--
        if (remaining <= 0) finish(failure)
      }
    }
    if (Build.VERSION.SDK_INT >= 33) app.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
    else app.registerReceiver(receiver, IntentFilter(action))
    handler.postDelayed({ finish("No answer from the SIM") }, 60_000)
    try {
      val flags = PendingIntent.FLAG_ONE_SHOT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
      val intents = ArrayList((0 until parts.size).map { i ->
        PendingIntent.getBroadcast(app, counter.incrementAndGet(), Intent(action).setPackage(app.packageName).putExtra("part", i), flags)
      })
      if (parts.size == 1) manager(app).sendTextMessage(phone, null, text, intents[0], null)
      else manager(app).sendMultipartTextMessage(phone, null, parts, intents, null)
    } catch (e: Exception) {
      finish("Could not send: ${e.message ?: "unknown error"}")
    }
  }
}
