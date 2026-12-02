package cc.craftingtable.r1.settings

import cc.craftingtable.r1.net.LocalTrust
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.WritableMap

/**
 * Settings for JS. Returns the orchestrator URL and whether a token is saved,
 * never the token itself.
 */
class R1SettingsModule(ctx: ReactApplicationContext) : ReactContextBaseJavaModule(ctx) {
  private val store = SettingsStore(ctx)

  override fun getName() = "R1Settings"

  /** On first launch after upgrading from the Capacitor app, imports its saved values once. */
  @ReactMethod
  fun load(promise: Promise) {
    if (store.legacy.isNotEmpty() || store.brain.isNotEmpty()) {
      if (store.legacy.isEmpty()) store.legacy = "none"
      promise.resolve(snapshot())
      return
    }
    LegacyImport.run(reactApplicationContext) { brain, token ->
      if (brain.isNotBlank()) {
        store.brain = brain.trim()
        if (token.isNotBlank()) store.setToken(token.trim())
        store.legacy = "imported"
      } else {
        store.legacy = "none"
      }
      promise.resolve(snapshot())
    }
  }

  /**
   * brain: new URL. token: null = keep the saved token, "" = clear it, else replace.
   * Rejects (code "untrusted") if the URL isn't a local-network orchestrator.
   */
  @ReactMethod
  fun save(brain: String, token: String?, fast: Double, promise: Promise) {
    val verdict = LocalTrust.check(brain)
    if (verdict is LocalTrust.Verdict.Bad) {
      promise.reject("untrusted", verdict.reason)
      return
    }
    store.brain = (verdict as LocalTrust.Verdict.Ok).base
    if (token != null) store.setToken(token.trim())
    store.fast = fast.toInt().coerceIn(1, 200)
    promise.resolve(snapshot())
  }

  @ReactMethod
  fun setFast(fast: Double, promise: Promise) {
    store.fast = fast.toInt().coerceIn(1, 200)
    promise.resolve(snapshot())
  }

  private fun snapshot(): WritableMap {
    val m = Arguments.createMap()
    val brain = store.brain
    m.putString("brain", brain)
    m.putBoolean("hasToken", store.token.isNotEmpty())
    m.putInt("fast", store.fast)
    m.putString("legacy", store.legacy)
    val v = LocalTrust.check(brain)
    m.putBoolean("trusted", v is LocalTrust.Verdict.Ok)
    m.putString("trustReason", (v as? LocalTrust.Verdict.Bad)?.reason ?: "")
    return m
  }
}
