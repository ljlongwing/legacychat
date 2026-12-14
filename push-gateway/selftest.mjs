// Runs the worker under Node with the real service account against a fake token:
// proves OAuth signing works and that a bad token comes back as "rejected".
import fs from 'node:fs';
import worker from './worker.js';
const env = { FCM_SERVICE_ACCOUNT: fs.readFileSync(process.argv[2], 'utf8') };
const call = (m, b) => worker.fetch(new Request('https://x/_matrix/push/v1/notify', { method: m, body: b }), env);
const g = await (await call('GET')).json();
console.assert(g.gateway === 'matrix', 'discovery'); console.log('GET', g);
const n = { notification: { event_id: '$e', room_id: '!r:x', counts: { unread: 1 }, prio: 'high',
  devices: [{ app_id: 'io.github.ljlongwing.legacychat.TEST', pushkey: 'fake-token', data: { format: 'event_id_only', client_name: 'c' } },
            { app_id: 'someone.else', pushkey: 'other' }] } };
const r = await (await call('POST', JSON.stringify(n))).json();
console.log('POST', r);
console.assert(r.rejected.includes('fake-token') && r.rejected.includes('other'), 'rejects');
const bad = await call('POST', 'nope'); console.assert(bad.status === 400, 'bad body'); console.log('bad body', bad.status);
