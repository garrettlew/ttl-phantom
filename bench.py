import time
from scapy.all import IP, TCP, send

pkt = IP(src="10.0.2.10", dst="10.0.1.1", ttl=3) / TCP(sport=4444, dport=12345, flags="SA", seq=2000, ack=1001)
N = 2000
start = time.time()
send([pkt]*N, verbose=0, inter=0)
elapsed = time.time() - start
print(f"{N} packets in {elapsed:.2f}s -> {N/elapsed:.0f} pps")