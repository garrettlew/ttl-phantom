#!/bin/sh
FW=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.FW\.')
PID=$(docker inspect -f '{{.State.Pid}}' "$FW")
CL=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.Client\.')
echo "FW PID=$PID"
mkdir -p /tmp/suri-log; sudo rm -f /tmp/suri-log/eve.json /tmp/suri-log/fast.log /tmp/suri-log/suricata.log
# TTL-floor rule ALONE (ttl<=3, written ttl:<4 since Suricata has no <=). The server is 2 hops
# past the FW, so a packet arriving at the FW needs TTL>=3 to reach it. The crafted desync packet
# arrives at the FW at TTL=2 (crafted TTL 3, minus one hop at R1); legit client traffic arrives at
# ~TTL 63. ttl<=3 drops the attack, never legit. Run with NO content rule, to prove the TTL rule
# stops the short-TTL desync packet by itself (non-circular).
cat > /tmp/phantom.rules <<'RULES'
drop ip any any -> any any (msg:"short-TTL desync packet dropped (ttl<=3 at FW)"; ttl:<4; sid:1000003; rev:2;)
RULES
sudo pkill -9 -f suricata 2>/dev/null; sleep 1
echo "=== start Suricata inline (IPS) with TTL-floor rule ONLY (ttl<=3 / ttl:<4) ==="
sudo setsid nsenter -t "$PID" -n suricata -q 0 --runmode workers -c /etc/suricata/suricata.yaml -S /tmp/phantom.rules -l /tmp/suri-log </dev/null >/tmp/suri-log/run.out 2>&1 &
i=0; while [ $i -lt 30 ]; do grep -q "Engine started" /tmp/suri-log/suricata.log 2>/dev/null && break; sleep 2; i=$((i+1)); done
echo "suricata procs: $(pgrep -fc suricata)"
grep -iE "rules successfully loaded|Engine started|<Error>|<Fatal>" /tmp/suri-log/suricata.log | tail -4
sudo nsenter -t "$PID" -n nft insert rule inet filter forward queue num 0 bypass && echo "queue rule in"
echo "=== CONTROL: legit HTTP (normal TTL ~63 at FW) must still pass ==="
docker exec "$CL" python3 -c "import urllib.request; print('HTTP', urllib.request.urlopen('http://10.0.4.2/',timeout=6).status)" 2>&1 | tail -1
PRE=$(sudo wc -l < /tmp/suri-log/fast.log 2>/dev/null || echo 0)
echo "=== fire data-insertion (short TTL=3, arrives at FW as TTL 2) ==="
python3 /opt/gns3/phantom-sweep.py --variants data --sources ac --protos v4 --ttls 3 2>&1 | grep -E 'passed_fw|DESYNC|stopped|reached' | tail -1
sleep 3
echo "=== TTL rule drop line (new fast.log lines) ==="
sudo tail -n +$((PRE+1)) /tmp/suri-log/fast.log 2>/dev/null | tail -8
echo "=== cleanup -> baseline ==="
H=$(sudo nsenter -t "$PID" -n nft -a list chain inet filter forward | sed -n 's/.*queue.*# handle \([0-9]*\).*/\1/p')
[ -n "$H" ] && sudo nsenter -t "$PID" -n nft delete rule inet filter forward handle $H && echo "queue rule removed"
sudo pkill -9 -f suricata; sleep 1
echo "suricata procs: $(pgrep -fc suricata)"
echo "queue rules in FW (0=clean): $(docker exec "$FW" nft list ruleset | grep -c queue)"
