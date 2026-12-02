package cc.craftingtable.r1.face

import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.LifecycleEventListener
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod

/**
 * JS → face commands, face → JS events ("R1FaceEvent"), and app lifecycle
 * forwarding so the cat pauses its clocks and frames while R1 is in the background.
 */
class R1FaceModule(private val ctx: ReactApplicationContext) :
    ReactContextBaseJavaModule(ctx), LifecycleEventListener {

  override fun getName() = NAME

  override fun initialize() {
    super.initialize()
    ctx.addLifecycleEventListener(this)
    FaceEngine.onFaceEvent = { ev ->
      val map = Arguments.createMap()
      for ((k, v) in ev) {
        when (v) {
          null -> map.putNull(k)
          is String -> map.putString(k, v)
          is Boolean -> map.putBoolean(k, v)
          is Int -> map.putInt(k, v)
          is Number -> map.putDouble(k, v.toDouble())
          else -> map.putString(k, v.toString())
        }
      }
      if (ctx.hasActiveReactInstance()) ctx.emitDeviceEvent(EVENT, map)
    }
  }

  override fun invalidate() {
    FaceEngine.onFaceEvent = null
    ctx.removeLifecycleEventListener(this)
    super.invalidate()
  }

  /** mood: "" | "listening" | "thinking" | "talking"; turn ties it to one conversation turn. */
  @ReactMethod
  fun setMood(mood: String, turn: Double) {
    FaceEngine.send("setMood", mapOf("mood" to mood, "turn" to turn.toInt()))
  }

  @ReactMethod
  fun configure(fast: Double) {
    FaceEngine.send("configure", mapOf("fast" to fast.toInt().coerceIn(1, 200)))
  }

  @ReactMethod fun quiet() = FaceEngine.send("quiet")

  @ReactMethod fun slowBlink() = FaceEngine.send("slowBlink")

  // Required by NativeEventEmitter on Android.
  @ReactMethod fun addListener(@Suppress("UNUSED_PARAMETER") eventName: String) {}

  @ReactMethod fun removeListeners(@Suppress("UNUSED_PARAMETER") count: Double) {}

  override fun onHostResume() = FaceEngine.resumed()

  override fun onHostPause() = FaceEngine.paused()

  override fun onHostDestroy() = FaceEngine.paused()

  companion object {
    const val NAME = "R1Face"
    const val EVENT = "R1FaceEvent"
  }
}
