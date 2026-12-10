#!/usr/bin/env python3
# The target service (Ts, 10.1.0.10). Answers a one line request, and drops a
# connection after --idle seconds of silence. It drops it abortively, a RST with no
# TIME_WAIT, so the attacker can reuse the exact same 4-tuple afterwards. The short
# idle here versus FW1's 24h conntrack timeout is the asymmetry the attack leans
# on. phantom-attack.sh starts this with --idle 10.
#   python3 server.py --idle 10
import argparse, socket, struct, threading, time, sys

def ts(): return time.strftime("%H:%M:%S")

def abortive_close(conn):
    # SO_LINGER onoff=1, linger=0 makes close() send a RST and skip TIME_WAIT
    conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    conn.close()

def handle(conn, addr, idle):
    peer = f"{addr[0]}:{addr[1]}"
    print(f"[{ts()}] + connection from {peer}", flush=True)
    conn.settimeout(idle)
    try:
        while True:
            try:
                data = conn.recv(4096)
            except socket.timeout:
                print(f"[{ts()}] ! {peer} idle > {idle}s, abortive close (RST)", flush=True)
                abortive_close(conn); return
            if not data:
                print(f"[{ts()}] - {peer} closed by peer", flush=True)
                conn.close(); return
            print(f"[{ts()}]   {peer} >> {data!r}", flush=True)
            conn.sendall(b"OK " + data)
    except OSError as e:
        print(f"[{ts()}] ! {peer} error: {e}", flush=True)
        try: conn.close()
        except OSError: pass

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=9000)
    ap.add_argument("--idle", type=int, default=10)
    a = ap.parse_args()
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((a.host, a.port)); s.listen(16)
    print(f"[{ts()}] server listening on {a.host}:{a.port} idle={a.idle}s", flush=True)
    try:
        while True:
            conn, addr = s.accept()
            threading.Thread(target=handle, args=(conn, addr, a.idle), daemon=True).start()
    except KeyboardInterrupt:
        print("\nbye", flush=True); sys.exit(0)

if __name__ == "__main__":
    main()
