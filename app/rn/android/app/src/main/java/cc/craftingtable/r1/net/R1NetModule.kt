package cc.craftingtable.r1.net

import cc.craftingtable.r1.settings.SettingsStore
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import java.io.IOException
import java.net.InetAddress
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Dns
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONObject

/** Only hands out addresses on the local network; anything else fails the call. */
object PrivateOnlyDns : Dns {
  override fun lookup(hostname: String): List<InetAddress> {
    val all = Dns.SYSTEM.lookup(hostname)
    val local = all.filter { LocalTrust.isPrivate(it) }
    if (local.isEmpty()) throw UnknownHostException("not-local")
    return local
  }
}

/**
 * The only way R1 talks to the network. Every request:
 *   - goes to the saved orchestrator (URL + token read here, not passed from JS),
 *   - must pass LocalTrust, and connects only to private addresses,
 *   - never follows redirects (a redirect could point off the LAN),
 *   - can be cancelled by id, so a quieted turn's reply never lands.
 * Errors come back as short codes; neither the token nor response bodies are logged.
 */
class R1NetModule(ctx: ReactApplicationContext) : ReactContextBaseJavaModule(ctx) {
  private val store = SettingsStore(ctx)
  private val calls = ConcurrentHashMap<String, Call>()
  private val client: OkHttpClient =
      OkHttpClient.Builder()
          .dns(PrivateOnlyDns)
          .proxy(java.net.Proxy.NO_PROXY) // a system proxy would resolve names for us
          .followRedirects(false)
          .followSslRedirects(false)
          .retryOnConnectionFailure(false)
          .connectTimeout(4, TimeUnit.SECONDS)
          .readTimeout(60, TimeUnit.SECONDS)
          .callTimeout(75, TimeUnit.SECONDS)
          .build()

  override fun getName() = "R1Net"

  /** POST {base}/chat {prompt} → resolves reply text. Rejects with a short code. */
  @ReactMethod
  fun chat(requestId: String, prompt: String, promise: Promise) {
    val base = trustedBase(promise) ?: return
    val body = JSONObject().put("prompt", prompt).toString().toRequestBody(JSON)
    val req = authed(Request.Builder().url("$base/chat").post(body)).build()
    enqueue(requestId, req, promise) { res ->
      val text = res.body?.string().orEmpty()
      val reply = try { JSONObject(text).optString("reply", "") } catch (_: Exception) { null }
      if (reply == null) promise.reject("bad-reply", "bad-reply") else promise.resolve(reply.trim())
    }
  }

  /** GET {base}/health → resolves true, for the settings "test" button. */
  @ReactMethod
  fun health(requestId: String, promise: Promise) {
    val base = trustedBase(promise) ?: return
    val req = authed(Request.Builder().url("$base/health").get()).build()
    enqueue(requestId, req, promise) { promise.resolve(true) }
  }

  @ReactMethod
  fun cancel(requestId: String) {
    calls.remove(requestId)?.cancel()
  }

  private fun trustedBase(promise: Promise): String? {
    return when (val v = LocalTrust.check(store.brain)) {
      is LocalTrust.Verdict.Ok -> v.base
      is LocalTrust.Verdict.Bad -> {
        promise.reject(if (v.reason == "not-set") "not-set" else "untrusted", v.reason)
        null
      }
    }
  }

  private fun authed(b: Request.Builder): Request.Builder {
    b.header("User-Agent", "R1-phone")
    val t = store.token
    if (t.isNotEmpty()) b.header("Authorization", "Bearer $t")
    return b
  }

  private fun enqueue(id: String, req: Request, promise: Promise, ok: (Response) -> Unit) {
    val call = client.newCall(req)
    calls[id]?.cancel()
    calls[id] = call
    call.enqueue(object : Callback {
      override fun onFailure(call: Call, e: IOException) {
        calls.remove(id, call)
        val code = when {
          call.isCanceled() -> "cancelled"
          e is UnknownHostException && e.message == "not-local" -> "untrusted"
          e is java.net.SocketTimeoutException || e is java.io.InterruptedIOException -> "timeout"
          else -> "unreachable"
        }
        promise.reject(code, code)
      }

      override fun onResponse(call: Call, response: Response) {
        calls.remove(id, call)
        response.use { res ->
          when {
            call.isCanceled() -> promise.reject("cancelled", "cancelled")
            res.isRedirect -> promise.reject("redirect", "redirect")
            res.code == 401 || res.code == 403 -> promise.reject("auth", "auth")
            !res.isSuccessful -> promise.reject("http", "http ${res.code}")
            else -> ok(res)
          }
        }
      }
    })
  }

  override fun invalidate() {
    calls.values.forEach { it.cancel() }
    calls.clear()
    super.invalidate()
  }

  companion object {
    private val JSON = "application/json; charset=utf-8".toMediaType()
  }
}
