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
docker exec "$(n FW)" sh -c 'nft -f - <<NFT
flush ruleset
table inet filter {
  chain forward {
    type filter hook forward priority 0; policy drop;
    ct state invalid log prefix "FW-INVALID " drop
    ct state established,related accept
    ip daddr 10.0.4.2 tcp dport 80 ct state new log prefix "FW-NEW4 " accept
    ip6 daddr fd00:4::2 tcp dport 80 ct state new log prefix "FW-NEW6 " accept
    icmp type echo-request accept
    icmpv6 type echo-request accept
    icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-advert } accept
    log prefix "FW-DROP " drop
  }
}
NFT'
echo "Roles applied."
echo "--- FW ruleset ---"; docker exec "$(n FW)" nft list ruleset
echo "--- FW conntrack (v4) ---"; docker exec "$(n FW)" conntrack -L 2>/dev/null
echo "--- FW conntrack (v6) ---"; docker exec "$(n FW)" conntrack -L -f ipv6 2>/dev/null
