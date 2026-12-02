import { checkOrchestratorUrl, isLocalHost } from '../src/trust';

test.each([
  ['http://192.168.1.20:8000', 'http://192.168.1.20:8000'],
  ['http://192.168.1.20:8000/', 'http://192.168.1.20:8000'],
  ['HTTP://10.0.0.5', 'http://10.0.0.5'],
  ['http://172.20.1.1:8000/r1/', 'http://172.20.1.1:8000/r1'],
  ['http://localhost:8000', 'http://localhost:8000'],
  ['http://laptop:8000', 'http://laptop:8000'],
  ['https://mac.local:8443', 'https://mac.local:8443'],
  ['http://100.101.2.3:8000', 'http://100.101.2.3:8000'],
  ['http://[fd00::12]:8000', 'http://[fd00::12]:8000'],
])('accepts local %s', (raw, base) => {
  expect(checkOrchestratorUrl(raw)).toEqual({ ok: true, base });
});

test.each([
  ['', 'not-set'],
  ['192.168.1.20:8000', 'not-a-url'],
  ['ftp://192.168.1.20', 'scheme'],
  ['https://example.com', 'not-local'],
  ['http://8.8.8.8', 'not-local'],
  ['http://172.32.0.1', 'not-local'],
  ['http://100.128.0.1', 'not-local'],
  ['http://user:pw@192.168.1.2', 'userinfo'],
  ['http://192.168.1.2/?x=1', 'query'],
  ['http://evil.com.local.example.org', 'not-local'],
])('rejects %s', (raw, reason) => {
  expect(checkOrchestratorUrl(raw)).toEqual({ ok: false, reason });
});

test('ipv6 rules', () => {
  expect(isLocalHost('[::1]')).toBe(true);
  expect(isLocalHost('2001:4860::8888')).toBe(false);
});
