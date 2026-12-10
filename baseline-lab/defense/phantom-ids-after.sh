#!/bin/sh
echo "suricata procs: $(pgrep -fc suricata)"
PRE=$(sudo wc -l < /tmp/suri-log/fast.log 2>/dev/null || echo 0)
echo "fast.log lines before attack: $PRE"
echo "=== AFTER: fire the SAME data-insertion with Suricata inline ==="
python3 /opt/gns3/phantom-sweep.py --variants data --sources ac --protos v4 --ttls 3 2>&1 | grep -E 'passed_fw|DESYNC|stopped|reached|setup' | tail -2
sleep 3
echo "=== NEW Suricata fast.log alerts (the catch) ==="
sudo tail -n +$((PRE+1)) /tmp/suri-log/fast.log 2>/dev/null | tail -8
echo "=== eve alert signatures + action ==="
sudo grep '"event_type":"alert"' /tmp/suri-log/eve.json 2>/dev/null | grep -oE '"action":"[a-z]+"|"signature":"[^"]*"' | sort | uniq -c
