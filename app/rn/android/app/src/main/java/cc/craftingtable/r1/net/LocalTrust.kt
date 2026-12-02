package cc.craftingtable.r1.net

import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.URI

/**
 * R1 only talks to an orchestrator on the local network. This is the single
 * authority for that rule (the JS copy in src/trust.ts is only for instant UI
 * feedback). Two gates:
 *   1. the configured URL must name a local host (private/loopback IP literal,
 *      a single-label LAN name, or a local-only suffix such as .local / .lan);
 *   2. at connect time every DNS answer must be a private address (see
 *      [PrivateOnlyDns]), so a "local-looking" name can't resolve to the internet.
 */
object LocalTrust {
  private val LOCAL_SUFFIXES = listOf(".local", ".lan", ".home.arpa", ".internal", ".home", ".ts.net")

  sealed class Verdict {
    data class Ok(val base: String) : Verdict()
    data class Bad(val reason: String) : Verdict()
  }

  /** Normalises and checks an orchestrator base URL. Never echoes credentials. */
  fun check(raw: String?): Verdict {
    val s = raw?.trim().orEmpty()
    if (s.isEmpty()) return Verdict.Bad("not-set")
    val uri = try { URI(s) } catch (_: Exception) { return Verdict.Bad("not-a-url") }
    val scheme = uri.scheme?.lowercase()
    if (scheme != "http" && scheme != "https") return Verdict.Bad("scheme")
    if (uri.rawUserInfo != null) return Verdict.Bad("userinfo")
    if (uri.rawQuery != null || uri.rawFragment != null) return Verdict.Bad("query")
    val host = uri.host?.lowercase()?.removePrefix("[")?.removeSuffix("]") ?: return Verdict.Bad("no-host")
    if (!isLocalHostName(host)) return Verdict.Bad("not-local")
    val port = if (uri.port > 0) ":${uri.port}" else ""
    val hostPart = if (host.contains(':')) "[$host]" else host
    val path = (uri.rawPath ?: "").trimEnd('/')
    return Verdict.Ok("$scheme://$hostPart$port$path")
  }

  fun isLocalHostName(host: String): Boolean {
    if (host == "localhost") return true
    parseIpLiteral(host)?.let { return isPrivate(it) }
    if (!host.contains('.')) return host.isNotEmpty() && host.all { it.isLetterOrDigit() || it == '-' }
    return LOCAL_SUFFIXES.any { host.endsWith(it) }
  }

  /** Parses an IPv4/IPv6 literal without touching DNS; null for names. */
  fun parseIpLiteral(host: String): InetAddress? {
    val v4 = Regex("""^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$""").matchEntire(host)
    if (v4 != null) {
      val b = v4.groupValues.drop(1).map { it.toInt() }
      if (b.any { it > 255 }) return null
      return InetAddress.getByAddress(b.map { it.toByte() }.toByteArray())
    }
    if (host.contains(':') && host.all { it.isDigit() || it in 'a'..'f' || it == ':' || it == '.' }) {
      return try { InetAddress.getByName(host) } catch (_: Exception) { null } // literal: no lookup
    }
    return null
  }

  fun isPrivate(a: InetAddress): Boolean {
    if (a.isLoopbackAddress || a.isSiteLocalAddress || a.isLinkLocalAddress) return true
    val b = a.address
    if (a is Inet4Address) {
      val b0 = b[0].toInt() and 0xff
      val b1 = b[1].toInt() and 0xff
      return b0 == 100 && b1 in 64..127 // 100.64/10: CGNAT / Tailscale overlay, never internet-routed
    }
    if (a is Inet6Address) {
      return (b[0].toInt() and 0xfe) == 0xfc // fc00::/7 unique-local
    }
    return false
  }
}
