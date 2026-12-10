#!/bin/sh
FW=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.FW\.')
PID=$(docker inspect -f '{{.State.Pid}}' "$FW")
echo "FW PID=$PID"
mkdir -p /tmp/suri-log; rm -f /tmp/suri-log/eve.json /tmp/suri-log/fast.log /tmp/suri-log/suricata.log /tmp/suri-log/run.out
printf '%s\n' 'drop tcp any any -> any 80 (msg:"PHANTOM-INSERT short-TTL data insertion"; content:"PHANTOM-INSERT"; sid:1000001; rev:1;)' > /tmp/phantom.rules
sudo pkill -f suricata 2>/dev/null; sleep 1
echo "=== 1) start Suricata on NFQUEUE 0 in FW netns (IPS), detached ==="
sudo setsid nsenter -t "$PID" -n suricata -q 0 --runmode workers -c /etc/suricata/suricata.yaml -S /tmp/phantom.rules -l /tmp/suri-log </dev/null >/tmp/suri-log/run.out 2>&1 &
i=0; while [ $i -lt 30 ]; do grep -q "Engine started" /tmp/suri-log/suricata.log 2>/dev/null && break; sleep 2; i=$((i+1)); done
sleep 2
echo "suricata procs: $(pgrep -fc suricata)"
grep -iE "Engine started|NFQUEUE|Signal Received|<Error>|<Fatal>" /tmp/suri-log/suricata.log | tail -6
echo "=== 2) add queue rule (bypass) at TOP of FW forward chain ==="
sudo nsenter -t "$PID" -n nft insert rule inet filter forward queue num 0 bypass && echo "queue rule inserted OK" || echo "queue rule FAILED"
echo "=== FW forward chain head ==="
sudo nsenter -t "$PID" -n nft list chain inet filter forward | head -5
