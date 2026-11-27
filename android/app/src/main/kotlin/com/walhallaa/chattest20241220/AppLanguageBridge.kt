package com.walhallaa.chattest20241220

import android.app.Activity
import android.app.LocaleManager
import android.os.Build
import android.os.LocaleList
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** monkeyhub/app_language: the system per-app language (Android 13+), so the
 * in-app picker and Android's Settings > Apps > MonkeyHub > Language are one
 * setting. The activity declares `locale` in configChanges, so a change
 * reaches Flutter as a locale update without recreating the activity. */
object AppLanguageBridge {
    fun register(activity: Activity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "monkeyhub/app_language")
            .setMethodCallHandler { call, result ->
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    if (call.method == "supported") result.success(false)
                    else result.success(null)
                    return@setMethodCallHandler
                }
                val lm = activity.getSystemService(LocaleManager::class.java)
                when (call.method) {
                    "supported" -> result.success(lm != null)
                    "get" -> result.success(lm?.applicationLocales?.toLanguageTags() ?: "")
                    "set" -> {
                        val tag = call.argument<String>("tag") ?: ""
                        try {
                            lm?.applicationLocales =
                                if (tag.isEmpty()) LocaleList.getEmptyLocaleList()
                                else LocaleList.forLanguageTags(tag)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("set_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
