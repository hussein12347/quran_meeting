// Minimal ephemeral Nostr relay for p2p_rooms signaling (Cloudflare Worker +
// one Durable Object). It stores nothing, ships NO credentials and needs no
// secrets. It forwards kind 20000-29999 events to subscribers whose `#t`
// filter matches. It does not verify signatures (clients do); it only bounds
// sizes and rates. UNTESTED: deploy to your own account and test it first.
const MAX_EVENT_BYTES = 64 * 1024;
const MAX_SUBS = 8;
const MAX_TAGS_PER_SUB = 8;
const MAX_EVENTS_PER_10S = 60;

export default {
  async fetch(request, env) {
    if (request.headers.get('Upgrade') !== 'websocket') {
      return new Response('p2p_rooms ephemeral relay', { status: 200 });
    }
    const id = env.RELAY.idFromName('global');
    return env.RELAY.get(id).fetch(request);
  },
};

export class Relay {
  constructor() {
    this.sockets = new Map(); // ws -> { subs: Map<id, tags[]>, hits: number[] }
  }

  async fetch() {
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();
    const state = { subs: new Map(), hits: [] };
    this.sockets.set(server, state);
    server.addEventListener('message', (e) => this.onMessage(server, state, e.data));
    const drop = () => this.sockets.delete(server);
    server.addEventListener('close', drop);
    server.addEventListener('error', drop);
    return new Response(null, { status: 101, webSocket: client });
  }

  onMessage(ws, state, raw) {
    if (typeof raw !== 'string' || raw.length > MAX_EVENT_BYTES) return;
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!Array.isArray(msg)) return;
    if (msg[0] === 'REQ' && typeof msg[1] === 'string' && msg[2]) {
      const tags = msg[2]['#t'];
      if (!Array.isArray(tags) || tags.length === 0 || tags.length > MAX_TAGS_PER_SUB) return;
      if (state.subs.size >= MAX_SUBS && !state.subs.has(msg[1])) return;
      state.subs.set(msg[1], tags.filter((t) => typeof t === 'string'));
      ws.send(JSON.stringify(['EOSE', msg[1]]));
    } else if (msg[0] === 'CLOSE' && typeof msg[1] === 'string') {
      state.subs.delete(msg[1]);
    } else if (msg[0] === 'EVENT' && msg[1]) {
      const now = Date.now();
      state.hits = state.hits.filter((t) => now - t < 10000);
      if (state.hits.length >= MAX_EVENTS_PER_10S) return;
      state.hits.push(now);
      const ev = msg[1];
      if (typeof ev.kind !== 'number' || ev.kind < 20000 || ev.kind >= 30000) {
        ws.send(JSON.stringify(['OK', ev.id ?? '', false, 'blocked: ephemeral kinds only']));
        return;
      }
      const tags = (ev.tags ?? []).filter((t) => t[0] === 't').map((t) => t[1]);
      for (const [peer, st] of this.sockets) {
        if (peer === ws) continue;
        for (const [subId, wanted] of st.subs) {
          if (tags.some((t) => wanted.includes(t))) {
            try { peer.send(JSON.stringify(['EVENT', subId, ev])); } catch {}
          }
        }
      }
      ws.send(JSON.stringify(['OK', ev.id ?? '', true, '']));
    }
  }
}
