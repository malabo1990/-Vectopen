#!/usr/bin/env python3
"""Depurador falso de Godot: recibe los mensajes de --remote-debug y vuelca
los de tipo "error" (errores y avisos) en una línea cada uno."""
import socket, struct, sys, time, json
PORT = int(sys.argv[1]); DUR = float(sys.argv[2]); OUT = sys.argv[3]

def dec(b, o):
    h = struct.unpack_from("<I", b, o)[0]; o += 4
    t = h & 0xFF; f64 = h & (1 << 16)
    if t == 0: return None, o
    if t == 1: return bool(struct.unpack_from("<I", b, o)[0]), o + 4
    if t == 2:
        if f64: return struct.unpack_from("<q", b, o)[0], o + 8
        return struct.unpack_from("<i", b, o)[0], o + 4
    if t == 3:
        if f64: return struct.unpack_from("<d", b, o)[0], o + 8
        return struct.unpack_from("<f", b, o)[0], o + 4
    if t in (4, 21, 22) and t != 22:
        n = struct.unpack_from("<I", b, o)[0]; o += 4
        s = b[o:o + n].decode("utf-8", "replace"); o += n + ((4 - n % 4) % 4)
        return s, o
    if t == 28:
        n = struct.unpack_from("<I", b, o)[0] & 0x7FFFFFFF; o += 4
        if h & (0b11 << 16):   # array tipado: cabecera de tipo
            o += 4
        out = []
        for _ in range(n):
            v, o = dec(b, o); out.append(v)
        return out, o
    if t == 27:
        n = struct.unpack_from("<I", b, o)[0] & 0x7FFFFFFF; o += 4
        d = {}
        for _ in range(n):
            k, o = dec(b, o); v, o = dec(b, o); d[str(k)] = v
        return d, o
    if t == 34:
        n = struct.unpack_from("<I", b, o)[0]; o += 4
        out = []
        for _ in range(n):
            m = struct.unpack_from("<I", b, o)[0]; o += 4
            out.append(b[o:o + m].decode("utf-8", "replace").rstrip("\0")); o += m + ((4 - m % 4) % 4)
        return out, o
    raise ValueError("tipo %d" % t)

srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", PORT)); srv.listen(1); srv.settimeout(60)
c, _ = srv.accept(); c.settimeout(1.0)
buf = b""; t0 = time.time(); f = open(OUT, "w")
while time.time() - t0 < DUR:
    try:
        d = c.recv(1 << 16)
        if not d: break
        buf += d
    except socket.timeout:
        pass
    while len(buf) >= 4:
        n = struct.unpack_from("<I", buf, 0)[0]
        if len(buf) < 4 + n: break
        pkt = buf[4:4 + n]; buf = buf[4 + n:]
        try:
            msg, _ = dec(pkt, 0)
        except Exception as e:
            continue
        if isinstance(msg, list) and msg and msg[0] == "error":
            f.write(json.dumps(msg[2], ensure_ascii=False, default=str) + "\n"); f.flush()
f.close()
