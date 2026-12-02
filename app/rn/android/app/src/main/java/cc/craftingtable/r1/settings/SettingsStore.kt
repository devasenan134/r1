package cc.craftingtable.r1.settings

import android.content.Context
import android.content.SharedPreferences

/**
 * Device-only settings in app-private SharedPreferences (allowBackup=false, so
 * they never leave the phone). The token is write-only from JS: it is read here
 * and by R1NetModule, and never handed back across the bridge.
 */
class SettingsStore(context: Context) {
  private val prefs: SharedPreferences =
      context.applicationContext.getSharedPreferences("r1_settings", Context.MODE_PRIVATE)

  var brain: String
    get() = prefs.getString(K_BRAIN, "") ?: ""
    set(v) = prefs.edit().putString(K_BRAIN, v).apply()

  val token: String get() = prefs.getString(K_TOKEN, "") ?: ""

  fun setToken(v: String?) {
    if (v.isNullOrEmpty()) prefs.edit().remove(K_TOKEN).apply()
    else prefs.edit().putString(K_TOKEN, v).apply()
  }

  var fast: Int
    get() = prefs.getInt(K_FAST, 1)
    set(v) = prefs.edit().putInt(K_FAST, v).apply()

  /** "" = never looked; "none" = nothing to import; "imported" = took the old app's values. */
  var legacy: String
    get() = prefs.getString(K_LEGACY, "") ?: ""
    set(v) = prefs.edit().putString(K_LEGACY, v).apply()

  companion object {
    private const val K_BRAIN = "brain"
    private const val K_TOKEN = "token"
    private const val K_FAST = "fast"
    private const val K_LEGACY = "legacy_migration"
  }
}
