// Friendly Fire & Brimstone — multiplayer relay (v0.3).
//
// One Durable Object per room code. Every player (host included)
// opens ONE WebSocket to this relay; the room creator is Godot peer 1
// (the "server" in Godot's multiplayer API), joiners get random peer
// ids. The Durable Object does no game logic — it assigns ids, tells
// everyone who is in the room, and forwards binary game packets
// between peers. If the host leaves, the room is dead and everyone
// is disconnected (host-authoritative session, no host migration).
//
// Wire protocol (all frames binary):
//   byte 0 = 0  game packet
//     client -> relay: [0][target peer id i32 LE][channel u8][mode u8][payload]
//                      target 0 = broadcast to everyone else
//     relay -> client: [0][source peer id i32 LE][channel u8][mode u8][payload]
//   byte 0 = 1  control message, rest of frame is UTF-8 JSON:
//     relay -> client: {t:"welcome", id, peers:[ids already in room]}
//                      {t:"peer_joined", id}
//                      {t:"peer_left", id}
//                      {t:"error", message}
//     client -> relay: {t:"ping"}            (keepalive, ignored)
//                      {t:"kick", id}        (host only)
//
// Connect: wss://friendly-fire-relay.benmiller8291.workers.dev/room/<CODE>?role=host|join
// CODE is 4 chars from the client's unambiguous alphabet. role=host
// claims an empty room; role=join requires a host to already be there.

const MAX_PLAYERS = 8;

export class Room {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }

  // Live sockets with their attachments. State is always derived from
  // sockets (never cached in instance vars) so hibernation is safe.
  peers() {
    return this.ctx.getWebSockets().map((ws) => {
      const att = ws.deserializeAttachment() || {};
      return { ws, id: att.id || 0, role: att.role || "join" };
    });
  }

  sendControl(ws, obj) {
    const json = new TextEncoder().encode(JSON.stringify(obj));
    const frame = new Uint8Array(1 + json.length);
    frame[0] = 1;
    frame.set(json, 1);
    try {
      ws.send(frame);
    } catch (e) {
      // Socket already gone; close handler will clean up.
    }
  }

  broadcastControl(obj, exceptId) {
    for (const p of this.peers()) {
      if (p.id !== exceptId) this.sendControl(p.ws, obj);
    }
  }

  fail(ws, message) {
    // Accept-then-error so the Godot client gets a readable reason
    // instead of a bare connection failure.
    this.sendControl(ws, { t: "error", message });
    try {
      ws.close(4000, message);
    } catch (e) {}
  }

  async fetch(request) {
    const url = new URL(request.url);
    const role = url.searchParams.get("role") === "host" ? "host" : "join";
    const pair = new WebSocketPair();
    const client = pair[0];
    const server = pair[1];

    const existing = this.peers();
    const host = existing.find((p) => p.role === "host");

    if (role === "host" && host) {
      this.ctx.acceptWebSocket(server);
      this.fail(server, "That room code is already taken. Try hosting again.");
      return new Response(null, { status: 101, webSocket: client });
    }
    if (role === "join" && !host) {
      this.ctx.acceptWebSocket(server);
      this.fail(server, "No room with that code. Check the code and try again.");
      return new Response(null, { status: 101, webSocket: client });
    }
    if (existing.length >= MAX_PLAYERS) {
      this.ctx.acceptWebSocket(server);
      this.fail(server, "That room is full.");
      return new Response(null, { status: 101, webSocket: client });
    }

    let id;
    if (role === "host") {
      id = 1;
    } else {
      const taken = new Set(existing.map((p) => p.id));
      do {
        id = 2 + Math.floor(Math.random() * 0x7ffffffe);
      } while (taken.has(id));
    }

    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ id, role });
    this.sendControl(server, {
      t: "welcome",
      id,
      peers: existing.map((p) => p.id),
    });
    this.broadcastControl({ t: "peer_joined", id }, id);
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws, message) {
    const att = ws.deserializeAttachment() || {};
    const myId = att.id || 0;
    if (myId === 0) return; // rejected socket, ignore
    const data = new Uint8Array(message);
    if (data.length === 0) return;

    if (data[0] === 1) {
      // Control message from a client.
      let obj = null;
      try {
        obj = JSON.parse(new TextDecoder().decode(data.subarray(1)));
      } catch (e) {
        return;
      }
      if (obj.t === "kick" && att.role === "host" && typeof obj.id === "number") {
        const target = this.peers().find((p) => p.id === obj.id);
        if (target) {
          try {
            target.ws.close(4001, "Removed by host");
          } catch (e) {}
        }
      }
      // "ping" and anything else: ignore (keepalive only).
      return;
    }

    if (data[0] !== 0 || data.length < 7) return;
    const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
    const target = view.getInt32(1, true);
    // Rewrite header: target id becomes source id for the receiver.
    const out = new Uint8Array(data.length);
    out.set(data);
    new DataView(out.buffer).setInt32(1, myId, true);

    for (const p of this.peers()) {
      if (p.id === myId) continue;
      if (target !== 0 && p.id !== target) continue;
      try {
        p.ws.send(out);
      } catch (e) {}
    }
  }

  async webSocketClose(ws, code, reason, wasClean) {
    this.handleGone(ws);
  }

  async webSocketError(ws, error) {
    this.handleGone(ws);
  }

  handleGone(ws) {
    const att = ws.deserializeAttachment() || {};
    const id = att.id || 0;
    if (id === 0) return;
    // The closing socket may still appear in getWebSockets(); exclude it.
    const rest = this.peers().filter((p) => p.ws !== ws && p.id !== 0);
    for (const p of rest) {
      this.sendControl(p.ws, { t: "peer_left", id });
    }
    if (att.role === "host") {
      // Host left: session over. Close everyone so clients return to
      // solo instead of sitting in a dead room.
      for (const p of rest) {
        try {
          p.ws.close(4002, "Host left the room");
        } catch (e) {}
      }
    }
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/" || url.pathname === "/health") {
      return new Response(
        "friendly-fire-relay: OK. Connect to /room/<CODE>?role=host|join\n",
        { headers: { "content-type": "text/plain" } }
      );
    }
    const m = url.pathname.match(/^\/room\/([A-Za-z0-9]{4,8})$/);
    if (!m) {
      return new Response("not found\n", { status: 404 });
    }
    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("expected websocket upgrade\n", { status: 426 });
    }
    const code = m[1].toUpperCase();
    const id = env.ROOMS.idFromName(code);
    const stub = env.ROOMS.get(id);
    return stub.fetch(request);
  },
};
