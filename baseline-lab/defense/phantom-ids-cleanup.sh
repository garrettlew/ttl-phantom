#!/bin/sh
FW=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.FW\.')
PID=$(docker inspect -f '{{.State.Pid}}' "$FW")
OUT="$HOME/suricata-defense-20261208"
mkdir -p "$OUT"
echo "=== save evidence (before stopping suricata) ==="
sudo cp /tmp/suri-log/fast.log "$OUT/suricata-fast.log" 2>/dev/null
sudo sh -c "grep '\"event_type\":\"alert\"' /tmp/suri-log/eve.json > '$OUT/suricata-alerts.eve.json'" 2>/dev/null
sudo chown gns3:gns3 "$OUT"/* 2>/dev/null
echo "=== CLEANUP: remove queue rule FIRST ==="
H=$(sudo nsenter -t "$PID" -n nft -a list chain inet filter forward | sed -n 's/.*queue.*# handle \([0-9]*\).*/\1/p')
echo "queue rule handle=$H"
if [ -n "$H" ]; then sudo nsenter -t "$PID" -n nft delete rule inet filter forward handle $H && echo "queue rule removed"; fi
echo "=== stop suricata ==="
sudo pkill -f suricata; sleep 1; echo "suricata procs: $(pgrep -fc suricata)"
echo "=== FW ruleset back to baseline? ==="
echo "queue rules remaining (0=clean): $(docker exec "$FW" nft list ruleset | grep -c queue)"
echo "=== evidence saved in $OUT ==="
ls -la "$OUT"
