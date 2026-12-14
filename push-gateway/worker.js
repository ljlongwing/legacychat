// LegacyChat push gateway: Matrix push-gateway API -> Firebase Cloud Messaging.
// Stateless. Secret FCM_SERVICE_ACCOUNT = the Firebase service-account JSON.
// Payloads are event_id_only, so no message text ever passes through here.

const APP_ID_PREFIX = 'io.github.ljlongwing.legacychat';
const MAX_BODY = 64 * 1024;

let cached = null; // { token, exp } Google OAuth access token, reused per isolate

const b64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const b64urlStr = (s) => b64url(new TextEncoder().encode(s));

async function accessToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 300 > now) return cached.token;
  const header = b64urlStr(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64urlStr(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    'pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key,
    new TextEncoder().encode(`${header}.${claims}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(sig)}`,
    }),
  });
  if (!res.ok) throw new Error(`oauth ${res.status}`);
  const j = await res.json();
  cached = { token: j.access_token, exp: now + (j.expires_in || 3600) };
  return cached.token;
}

// FCM data values must be strings; the app's parser JSON-decodes counts/devices.
function fcmData(n, device) {
  const { url, format, ...data } = device.data || {};
  const out = {
    counts: JSON.stringify(n.counts || {}),
    devices: JSON.stringify([{ ...device, data }]),
  };
  for (const k of ['event_id', 'room_id', 'prio', 'type', 'sender']) {
    if (typeof n[k] === 'string') out[k] = n[k];
  }
  return out;
}

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json' } });

export default {
  async fetch(req, env) {
    const { pathname } = new URL(req.url);
    if (pathname !== '/_matrix/push/v1/notify') return json({ error: 'not found' }, 404);
    if (req.method === 'GET') return json({ gateway: 'matrix' }); // UnifiedPush-style discovery
    if (req.method !== 'POST') return json({ error: 'method' }, 405);

    const body = await req.text();
    if (body.length > MAX_BODY) return json({ error: 'too large' }, 413);
    let n;
    try { n = JSON.parse(body).notification; } catch { n = null; }
    if (!n || !Array.isArray(n.devices)) return json({ error: 'bad request' }, 400);

    const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT);
    const rejected = [];
    for (const d of n.devices.slice(0, 20)) {
      if (typeof d.pushkey !== 'string' || !String(d.app_id).startsWith(APP_ID_PREFIX)) {
        if (typeof d.pushkey === 'string') rejected.push(d.pushkey);
        continue;
      }
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
          method: 'POST',
          headers: {
            authorization: `Bearer ${await accessToken(sa)}`,
            'content-type': 'application/json',
          },
          body: JSON.stringify({
            message: {
              token: d.pushkey,
              data: fcmData(n, d),
              android: { priority: n.prio === 'low' ? 'normal' : 'high' },
            },
          }),
        });
      if (res.ok) continue;
      const err = await res.text();
      // Dead/unknown token: tell the homeserver so it drops the pusher.
      if (res.status === 404 || /UNREGISTERED|INVALID_ARGUMENT/.test(err)) rejected.push(d.pushkey);
      else return json({ error: `fcm ${res.status}` }, 502); // homeserver retries later
    }
    return json({ rejected });
  },
};
