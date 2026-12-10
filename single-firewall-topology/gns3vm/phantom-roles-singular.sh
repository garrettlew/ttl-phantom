#!/bin/sh
n() { docker ps --format '{{.Names}}' | grep -m1 "GNS3\.$1\."; }

for node in Client Server; do
  IF=eth0; [ "$node" = Server ] && IF=eth1
  docker exec "$(n $node)" sh -c "
    if command -v ethtool >/dev/null 2>&1; then
      for k in gro gso tso lro rx tx sg; do ethtool -K $IF \$k off 2>/dev/null; done
    fi
    sysctl -w net.ipv4.conf.all.rp_filter=0 >/dev/null 2>&1
    sysctl -w net.ipv4.conf.default.rp_filter=0 >/dev/null 2>&1
  "
done

for node in AttackerC AttackerS; do
  docker exec "$(n $node)" sh -c '
    if command -v ethtool >/dev/null 2>&1; then
      for k in gro gso tso lro rx tx sg; do ethtool -K eth0 $k off 2>/dev/null; done
    fi
    nft delete table inet craft 2>/dev/null
    nft add table inet craft
    nft add chain inet craft output "{ type filter hook output priority 0 ; policy accept ; }"
    nft add rule inet craft output tcp flags rst drop
  '
done

echo "Roles applied. Firewall now lives on VyOS-1."
