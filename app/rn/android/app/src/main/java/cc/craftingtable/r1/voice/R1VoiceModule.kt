package cc.craftingtable.r1.voice

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import java.util.concurrent.ConcurrentHashMap

/**
 * Private voice for R1.
 *
 * STT: ONLY Android's on-device recognizer (SpeechRecognizer.createOnDeviceSpeechRecognizer,
 * API 31+). There is deliberately no fallback to the default recognizer and no
 * "prefer offline" hint on it: the default service may stream audio to a server.
 * If on-device recognition isn't available, R1 says so and the user types.
 *
 * TTS: Android TextToSpeech, but only with a voice that is installed and needs no
 * network (Voice.isNetworkConnectionRequired == false, no network-synthesis
 * feature). If there is no such voice, R1 stays silent and shows captions.
 *
 * Nothing here starts on its own; JS calls listen()/speak() only for a
 * conversation the user started.
 */
class R1VoiceModule(private val ctx: ReactApplicationContext) : ReactContextBaseJavaModule(ctx) {
  private val main = Handler(Looper.getMainLooper())

  // ---- STT state (main thread only) ----
  private var recognizer: SpeechRecognizer? = null
  private var listenPromise: Promise? = null
  private var sttLanguage = "en-US"

  // ---- TTS state ----
  private var tts: TextToSpeech? = null
  @Volatile private var ttsState = "idle" // idle | pending | ok | none | init-failed
  @Volatile private var voice: Voice? = null
  private val ttsWaiters = mutableListOf<() -> Unit>()
  private val utterances = ConcurrentHashMap<String, Promise>()
  private var uttSeq = 0

  override fun getName() = "R1Voice"

  // =================================================================== status
  /** Resolves {stt, tts, sdk}; stt ∈ ok|no-api|no-service|no-language|downloadable|pending|unknown. */
  @ReactMethod
  fun status(promise: Promise) {
    ensureTts {
      sttStatus { stt ->
        val m = Arguments.createMap()
        m.putString("stt", stt)
        m.putString("tts", ttsState)
        m.putString("ttsVoice", voice?.name ?: "")
        m.putInt("sdk", Build.VERSION.SDK_INT)
        m.putBoolean("micGranted", micGranted())
        promise.resolve(m)
      }
    }
  }

  private fun micGranted() =
      ContextCompat.checkSelfPermission(ctx, Manifest.permission.RECORD_AUDIO) ==
          PackageManager.PERMISSION_GRANTED

  private fun sttStatus(cb: (String) -> Unit) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return cb("no-api")
    main.post { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) sttStatusOnMain(cb) }
  }

  @RequiresApi(Build.VERSION_CODES.S)
  private fun sttStatusOnMain(cb: (String) -> Unit) {
    val available = try { SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx) } catch (_: Throwable) { false }
    if (!available) return cb("no-service")
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return cb("ok")
    checkLanguage(cb)
  }

  @RequiresApi(Build.VERSION_CODES.TIRAMISU)
  private fun checkLanguage(cb: (String) -> Unit) {
    val r = try { SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx) } catch (_: Throwable) { null }
    if (r == null) return cb("no-service")
    var answered = false
    fun answer(s: String) {
      if (answered) return
      answered = true
      main.post { try { r.destroy() } catch (_: Throwable) {} }
      cb(s)
    }
    try {
      r.checkRecognitionSupport(recognizerIntent("en-US"), ContextCompat.getMainExecutor(ctx),
          object : RecognitionSupportCallback {
            override fun onSupportResult(s: RecognitionSupport) {
              val installed = pickEnglish(s.installedOnDeviceLanguages)
              when {
                installed != null -> { sttLanguage = installed; answer("ok") }
                pickEnglish(s.pendingOnDeviceLanguages) != null -> answer("pending")
                pickEnglish(s.supportedOnDeviceLanguages) != null -> answer("downloadable")
                else -> answer("no-language")
              }
            }
            // Some on-device services can't answer support queries; listening still
            // reports ERROR_LANGUAGE_UNAVAILABLE if the model is missing.
            override fun onError(error: Int) = answer("unknown")
          })
    } catch (_: Throwable) { answer("unknown") }
    main.postDelayed({ answer("unknown") }, 3000)
  }

  private fun pickEnglish(langs: List<String>?): String? {
    if (langs.isNullOrEmpty()) return null
    return langs.firstOrNull { it.equals("en-US", true) } ?: langs.firstOrNull { it.lowercase().startsWith("en") }
  }

  /** Asks the on-device service to fetch its English model. Only from an explicit user action. */
  @ReactMethod
  fun downloadSpeechModel(promise: Promise) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return promise.reject("no-api", "no-api")
    main.post {
      try {
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
        r.triggerModelDownload(recognizerIntent("en-US"))
        main.postDelayed({ try { r.destroy() } catch (_: Throwable) {} }, 1000)
        promise.resolve(true)
      } catch (t: Throwable) {
        promise.reject("failed", "failed")
      }
    }
  }

  // =================================================================== STT
  private fun recognizerIntent(lang: String) =
      Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
      }

  /**
   * One utterance. Resolves {text, reason} with reason ∈ heard|silence|cancelled.
   * Rejects with code perm | unavailable | busy | error.
   */
  @ReactMethod
  fun listen(promise: Promise) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return promise.reject("unavailable", "no-api")
    if (!micGranted()) return promise.reject("perm", "perm")
    main.post { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) startListening(promise) }
  }

  @RequiresApi(Build.VERSION_CODES.S)
  private fun startListening(promise: Promise) {
    run {
      if (listenPromise != null) return promise.reject("busy", "busy")
      if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)) {
        return promise.reject("unavailable", "no-service")
      }
      val r = try { SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx) } catch (_: Throwable) { null }
          ?: return promise.reject("unavailable", "no-service")
      recognizer = r
      listenPromise = promise
      r.setRecognitionListener(object : RecognitionListener {
        override fun onResults(results: Bundle?) {
          val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim().orEmpty()
          settle { it.resolve(result(text, if (text.isEmpty()) "silence" else "heard")) }
        }

        override fun onError(error: Int) {
          settle { p ->
            when (error) {
              SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT ->
                  p.resolve(result("", "silence"))
              SpeechRecognizer.ERROR_CLIENT -> p.resolve(result("", "cancelled"))
              SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> p.reject("perm", "perm")
              SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                  p.reject("unavailable", "no-language")
              SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> p.reject("busy", "busy")
              else -> p.reject("error", "error-$error")
            }
          }
        }

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onPartialResults(partialResults: Bundle?) {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
      })
      try {
        r.startListening(recognizerIntent(sttLanguage))
      } catch (_: Throwable) {
        settle { it.reject("error", "start-failed") }
      }
    }
  }

  /** Stops the mic now. A pending listen() resolves {reason: "cancelled"}. */
  @ReactMethod
  fun stopListening() {
    main.post { settle { it.resolve(result("", "cancelled")) } }
  }

  /** Main thread: finish the current listen exactly once and release the recognizer. */
  private fun settle(fn: (Promise) -> Unit) {
    val p = listenPromise ?: return
    listenPromise = null
    recognizer?.let { r ->
      try { r.cancel() } catch (_: Throwable) {}
      try { r.destroy() } catch (_: Throwable) {}
    }
    recognizer = null
    fn(p)
  }

  private fun result(text: String, reason: String) =
      Arguments.createMap().apply {
        putString("text", text)
        putString("reason", reason)
      }

  // =================================================================== TTS
  private fun ensureTts(then: () -> Unit) {
    main.post {
      when (ttsState) {
        "ok", "none", "init-failed" -> then()
        "pending" -> ttsWaiters.add(then)
        else -> {
          ttsState = "pending"
          ttsWaiters.add(then)
          tts = TextToSpeech(ctx) { status -> main.post { onTtsInit(status) } }
        }
      }
    }
  }

  private fun onTtsInit(status: Int) {
    val t = tts
    if (status != TextToSpeech.SUCCESS || t == null) {
      ttsState = "init-failed"
    } else {
      val v = pickOfflineVoice(t)
      if (v != null && t.setVoice(v) == TextToSpeech.SUCCESS) {
        voice = v
        ttsState = "ok"
        t.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANT)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build())
        t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
          override fun onStart(id: String?) {}
          override fun onDone(id: String?) { id?.let { utterances.remove(it)?.resolve("done") } }
          @Deprecated("Deprecated in Java")
          override fun onError(id: String?) { id?.let { utterances.remove(it)?.resolve("error") } }
          override fun onError(id: String?, code: Int) { id?.let { utterances.remove(it)?.resolve("error") } }
          override fun onStop(id: String?, interrupted: Boolean) { id?.let { utterances.remove(it)?.resolve("stopped") } }
        })
      } else {
        ttsState = "none"
      }
    }
    val waiting = ttsWaiters.toList()
    ttsWaiters.clear()
    waiting.forEach { it() }
  }

  private fun isOffline(v: Voice): Boolean {
    val f = v.features ?: emptySet()
    return !v.isNetworkConnectionRequired &&
        !f.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) &&
        !f.contains(TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS)
  }

  private fun pickOfflineVoice(t: TextToSpeech): Voice? {
    val voices = try { t.voices } catch (_: Throwable) { null } ?: return null
    val english = voices.filter { isOffline(it) && it.locale.language == "en" }
    return english
        .sortedWith(compareByDescending<Voice> { it.locale.country == "US" }
            .thenByDescending { it.quality }
            .thenBy { it.latency })
        .firstOrNull()
  }

  /** Speaks one sentence with the offline voice; resolves done|stopped|error. Rejects "no-voice". */
  @ReactMethod
  fun speak(text: String, promise: Promise) {
    ensureTts {
      val t = tts
      val v = voice
      // Re-check every time: an engine update could swap the voice under us.
      if (ttsState != "ok" || t == null || v == null || t.voice?.let { isOffline(it) } != true) {
        return@ensureTts promise.reject("no-voice", "no-voice")
      }
      val id = "u${++uttSeq}"
      utterances[id] = promise
      t.setPitch(1.1f)
      t.setSpeechRate(1.0f)
      val params = Bundle()
      @Suppress("DEPRECATION")
      params.putString(TextToSpeech.Engine.KEY_FEATURE_EMBEDDED_SYNTHESIS, "true")
      if (t.speak(text, TextToSpeech.QUEUE_ADD, params, id) != TextToSpeech.SUCCESS) {
        utterances.remove(id)?.resolve("error")
      }
    }
  }

  /** Silences R1 immediately; every pending speak() resolves "stopped". */
  @ReactMethod
  fun stopSpeaking() {
    main.post {
      try { tts?.stop() } catch (_: Throwable) {}
      val pending = utterances.values.toList()
      utterances.clear()
      pending.forEach { it.resolve("stopped") }
    }
  }

  override fun invalidate() {
    main.post {
      settle { it.resolve(result("", "cancelled")) }
      try { tts?.stop(); tts?.shutdown() } catch (_: Throwable) {}
      tts = null
      ttsState = "idle"
    }
    super.invalidate()
  }
}
