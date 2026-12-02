/**
 * Instant UI feedback for the orchestrator URL field. The authority is native
 * (android/.../net/LocalTrust.kt): it re-checks on save and on every request,
 * and only connects to private addresses after DNS. Keep these rules in sync.
 */
const LOCAL_SUFFIXES = ['.local', '.lan', '.home.arpa', '.internal', '.home', '.ts.net'];

export type TrustVerdict = { ok: true; base: string } | { ok: false; reason: string };

function privateV4(parts: number[]): boolean {
  const [a, b] = parts;
  return (
    a === 10 ||
    a === 127 ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 169 && b === 254) ||
    (a === 100 && b >= 64 && b <= 127) // CGNAT / Tailscale overlay
  );
}

function privateV6(host: string): boolean {
  const h = host.toLowerCase();
  if (h === '::1') return true;
  const first = parseInt(h.split(':')[0] || '0', 16);
  return (first & 0xfe00) === 0xfc00 || (first & 0xffc0) === 0xfe80; // ULA, link-local
}

export function isLocalHost(hostIn: string): boolean {
  const host = hostIn.toLowerCase().replace(/^\[|\]$/g, '');
  if (!host) return false;
  if (host === 'localhost') return true;
  const v4 = host.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
  if (v4) {
    const parts = v4.slice(1).map(Number);
    return parts.every(p => p <= 255) && privateV4(parts);
  }
  if (host.includes(':')) return /^[0-9a-f:.]+$/.test(host) && privateV6(host);
  if (!host.includes('.')) return /^[a-z0-9-]+$/.test(host);
  return LOCAL_SUFFIXES.some(s => host.endsWith(s));
}

export function checkOrchestratorUrl(raw: string): TrustVerdict {
  const s = (raw || '').trim();
  if (!s) return { ok: false, reason: 'not-set' };
  const m = s.match(/^(https?):\/\/([^/?#]*)([^?#]*)(.*)$/i);
  if (!m) return { ok: false, reason: /^[a-z]+:/i.test(s) ? 'scheme' : 'not-a-url' };
  const [, scheme, authority, path, rest] = m;
  if (rest) return { ok: false, reason: 'query' };
  if (authority.includes('@')) return { ok: false, reason: 'userinfo' };
  const hp = authority.match(/^(\[[^\]]+\]|[^:]+)(?::(\d{1,5}))?$/);
  if (!hp) return { ok: false, reason: 'no-host' };
  const [, host, port] = hp;
  if (!isLocalHost(host)) return { ok: false, reason: 'not-local' };
  return {
    ok: true,
    base: `${scheme.toLowerCase()}://${host.toLowerCase()}${port ? ':' + port : ''}${path.replace(/\/+$/, '')}`,
  };
}
