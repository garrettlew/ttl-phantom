#!/bin/sh
CLIENT=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.Client\.')
FW=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.FW\.')
ATTC=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.AttackerC\.')
SERVER=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.Server\.')
echo "=== Step 7: legit HTTP Client -> Server ==="
docker exec "$CLIENT" python3 -c "import urllib.request; print('HTTP', urllib.request.urlopen('http://10.0.4.2/', timeout=4).status)"
echo "=== FW conntrack after legit request ==="
docker exec "$FW" conntrack -L 2>/dev/null
echo
echo "=== Step 8: craft TTL=3 SYN from AttackerC (sport=40001) ==="
docker exec "$ATTC" python3 -c "from scapy.all import *; send(IP(dst='10.0.4.2',ttl=3)/TCP(sport=40001,dport=80,flags='S'))" 2>&1 | tail -1
sleep 1
echo "=== FW: is the crafted flow tracked? ==="
docker exec "$FW" conntrack -L 2>/dev/null | grep 40001 || echo "NONE on FW"
echo "=== Server: does it know about 40001? ==="
docker exec "$SERVER" ss -tan | grep 40001 || echo "NONE on Server"
