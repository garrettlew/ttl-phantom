#!/bin/sh
# Runs on the GNS3 VM shell after phantom-config.sh. Same split as the old lab,
# config sets up the wiring, roles sets up behaviour. Here that means turning off
# NIC offload so scapy's hand built packets don't get coalesced or reordered, and
# turning off rp_filter so the asymmetric paths and A2's borrowed 10.1.1.10 don't
# get dropped. A1 also gets an nft rule that drops its own outbound RSTs, otherwise
# its kernel would reset the handshake scapy is driving in phase 6. A2 does not get
# that rule, it needs to send a RST in phase 7. The two firewalls are VyOS, they
# are configured by console paste, not from here.

n() { docker ps --format '{{.Names}}' | grep -m1 "GNS3\.$1\."; }

for node in R1 R2 R4 A1 A2 Server; do
  docker exec "$(n $node)" sh -c '
    for i in eth0 eth1 eth2; do
      if ip link show "$i" >/dev/null 2>&1 && command -v ethtool >/dev/null 2>&1; then
        for k in gro gso tso lro rx tx sg; do ethtool -K "$i" $k off 2>/dev/null; done
      fi
    done
    sysctl -w net.ipv4.conf.all.rp_filter=0 >/dev/null 2>&1
    sysctl -w net.ipv4.conf.default.rp_filter=0 >/dev/null 2>&1
  '
done

# A1 only, drop outbound RST so the kernel does not tear down scapy's phase 6
# handshake.
docker exec "$(n A1)" sh -c '
  nft delete table inet craft 2>/dev/null
  nft add table inet craft
  nft add chain inet craft output "{ type filter hook output priority 0 ; policy accept ; }"
  nft add rule inet craft output tcp flags rst drop
'

echo "Roles applied. A1 RST suppression on, A2 left alone so it can send the RST."
