package cc.craftingtable.r1.settings

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebView

/**
 * One-time import of the settings the user typed into the old Capacitor app.
 *
 * The Capacitor build (same applicationId, same debug certificate) kept the
 * orchestrator URL and token in WebView localStorage for origin http://localhost.
 * When this app is installed over it, that storage is still in the app's data
 * dir. A throwaway WebView with the same origin reads the two keys once, hands
 * them to native, and is destroyed. The old storage is left untouched so the
 * Capacitor build still works if it is reinstalled as a fallback.
 *
 * Nothing here loads remote content: the page is an inline string.
 */
object LegacyImport {
  private const val ORIGIN = "http://localhost/"
  private const val PAGE =
      "<script>R1Legacy.done(localStorage.getItem('brain')||'',localStorage.getItem('token')||'')</script>"

  @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
  fun run(context: Context, onDone: (brain: String, token: String) -> Unit) {
    val main = Handler(Looper.getMainLooper())
    main.post {
      var finished = false
      val web = try { WebView(context.applicationContext) } catch (_: Throwable) { null }
      if (web == null) { onDone("", ""); return@post }
      fun finish(b: String, t: String) {
        if (finished) return
        finished = true
        main.post { try { web.destroy() } catch (_: Throwable) {} }
        onDone(b, t)
      }
      web.settings.javaScriptEnabled = true
      web.settings.domStorageEnabled = true
      web.settings.allowFileAccess = false
      web.settings.allowContentAccess = false
      web.settings.blockNetworkLoads = true
      web.addJavascriptInterface(object {
        @JavascriptInterface fun done(b: String?, t: String?) = main.post { finish(b ?: "", t ?: "") }
      }, "R1Legacy")
      web.loadDataWithBaseURL(ORIGIN, PAGE, "text/html", "utf-8", null)
      main.postDelayed({ finish("", "") }, 4000) // never hang start-up on this
    }
  }
}
