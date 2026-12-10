#!/bin/sh
FW=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.FW\.')
PID=$(docker inspect -f '{{.State.Pid}}' "$FW")
SRV=$(docker ps --format '{{.Names}}' | grep -m1 'GNS3\.Server\.')
mkdir -p /tmp/suri-log; sudo rm -f /tmp/suri-log/eve.json /tmp/suri-log/fast.log /tmp/suri-log/suricata.log
# ALERT (not drop): we want to show the IDS SEES content the server never receives
printf '%s\n' 'alert tcp any any -> any 80 (msg:"PHANTOM-INSERT reassembled by IDS"; content:"PHANTOM-INSERT"; sid:1000002; rev:1;)' > /tmp/phantom.rules
sudo pkill -9 -f suricata 2>/dev/null; sleep 1
echo "=== start Suricata inline in ALERT mode (NFQUEUE, FW netns) ==="
sudo setsid nsenter -t "$PID" -n suricata -q 0 --runmode workers -c /etc/suricata/suricata.yaml -S /tmp/phantom.rules -l /tmp/suri-log </dev/null >/tmp/suri-log/run.out 2>&1 &
i=0; while [ $i -lt 30 ]; do grep -q "Engine started" /tmp/suri-log/suricata.log 2>/dev/null && break; sleep 2; i=$((i+1)); done
echo "suricata procs: $(pgrep -fc suricata)"
sudo nsenter -t "$PID" -n nft insert rule inet filter forward queue num 0 bypass && echo "queue rule in"
echo "=== start server-side capture (to prove the marker never arrives) ==="
docker exec "$SRV" sh -c 'rm -f /tmp/srvcap.pcap; (timeout 25 tcpdump -i any -w /tmp/srvcap.pcap tcp port 80 >/dev/null 2>&1 &)'
sleep 2
echo "=== fire the data-insertion (Suricata in alert mode -> it accepts, dies at R2) ==="
python3 /opt/gns3/phantom-sweep.py --variants data --sources ac --protos v4 --ttls 3 2>&1 | grep -E 'passed_fw|DESYNC|reached' | tail -1
sleep 4
echo
echo "=== IDS view: did Suricata reassemble/see PHANTOM-INSERT? ==="
echo "suricata PHANTOM-INSERT alerts: $(sudo grep -c PHANTOM-INSERT /tmp/suri-log/fast.log 2>/dev/null)"
sudo grep PHANTOM-INSERT /tmp/suri-log/fast.log 2>/dev/null | tail -1
echo "=== SERVER reality: did PHANTOM-INSERT ever arrive at the server? ==="
echo "PHANTOM-INSERT occurrences in server capture: $(docker exec "$SRV" sh -c 'strings /tmp/srvcap.pcap 2>/dev/null | grep -c PHANTOM-INSERT')"
echo "(server DID receive legit port-80 packets: $(docker exec "$SRV" sh -c 'tcpdump -r /tmp/srvcap.pcap 2>/dev/null | wc -l') total)"
echo
echo "=== cleanup -> baseline ==="
H=$(sudo nsenter -t "$PID" -n nft -a list chain inet filter forward | sed -n 's/.*queue.*# handle \([0-9]*\).*/\1/p')
[ -n "$H" ] && sudo nsenter -t "$PID" -n nft delete rule inet filter forward handle $H && echo "queue rule removed"
sudo pkill -9 -f suricata; sleep 1
echo "suricata procs: $(pgrep -fc suricata)"
echo "queue rules in FW (0=clean): $(docker exec "$FW" nft list ruleset | grep -c queue)"
