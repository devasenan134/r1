package cc.craftingtable.r1.face

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The one Flutter engine that draws the cat (app/cat_face). It is created once,
 * warmed at app start so the face is ready before React Native lays out, and
 * shared by every R1FaceView.
 *
 * Wire protocol on MethodChannel "r1/face" (see app/cat_face/lib/main.dart):
 *   host → face : setMood {mood, turn} · configure {fast} · quiet · slowBlink · doze · wake
 *   face → host : event {type: "interrupt" | "state", ...}
 */
object FaceEngine {
  const val CHANNEL = "r1/face"

  private var engine: FlutterEngine? = null
  private var channel: MethodChannel? = null
  private val main = Handler(Looper.getMainLooper())

  /** Set by R1FaceModule while a React instance is alive; null otherwise. */
  @Volatile var onFaceEvent: ((Map<String, Any?>) -> Unit)? = null

  fun warm(context: Context): FlutterEngine {
    engine?.let { return it }
    val e = FlutterEngine(context.applicationContext)
    e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
    val ch = MethodChannel(e.dartExecutor.binaryMessenger, CHANNEL)
    ch.setMethodCallHandler { call, result ->
      if (call.method == "event") {
        @Suppress("UNCHECKED_CAST")
        val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
        onFaceEvent?.invoke(args)
        result.success(null)
      } else {
        result.notImplemented()
      }
    }
    engine = e
    channel = ch
    return e
  }

  fun engine(context: Context): FlutterEngine = warm(context)

  /** Fire-and-forget call into the face. Safe from any thread. */
  fun send(method: String, args: Any? = null) {
    main.post { channel?.invokeMethod(method, args) }
  }

  fun resumed() = main.post { engine?.lifecycleChannel?.appIsResumed() }

  fun paused() = main.post { engine?.lifecycleChannel?.appIsPaused() }

  fun inactive() = main.post { engine?.lifecycleChannel?.appIsInactive() }
}
