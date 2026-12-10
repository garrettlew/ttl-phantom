#!/bin/sh
# Runs on the GNS3 VM shell. Gives every Debian node its addresses and static
# routes and turns on forwarding for the three routers, same docker exec idea as
# the old phantom-config. No routing daemon, everything is static here. The only
# clever bit is the forged identity 10.1.1.10, it lives on A1 for real and sits on
# A2 as a spare so A2 can wear it during phase 2. VyOS-2 and R4 permanently point
# that /32 at A2, so the only thing that ever moves between phases is one route on
# R2 (handled by phantom-attack.sh, not here). Run it after the nodes are green,
# then run phantom-roles.sh.

n() { docker ps --format '{{.Names}}' | grep -m1 "GNS3\.$1\."; }

# R1, between A1 and VyOS-1. eth2 faces A1, eth1 faces VyOS-1. Default everything
# else at VyOS-1.
docker exec "$(n R1)" sh -c '
  ip addr replace 10.1.1.1/24 dev eth2
  ip addr replace 10.1.2.1/30 dev eth1
  ip link set eth1 up; ip link set eth2 up
  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  ip route replace default via 10.1.2.2
'

# R2, the core. eth0 VyOS-1, eth1 Server, eth2 VyOS-2. It is the hub so it gets
# explicit routes for the far subnets instead of a default. The 10.1.1.10 return
# path lands here too, phantom-attack.sh toggles that one.
docker exec "$(n R2)" sh -c '
  ip addr replace 10.1.3.2/30 dev eth0
  ip addr replace 10.1.0.1/24  dev eth1
  ip addr replace 10.1.4.1/30  dev eth2
  ip link set eth0 up; ip link set eth1 up; ip link set eth2 up
  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  ip route replace 10.1.1.0/24 via 10.1.3.1
  ip route replace 10.1.2.0/30 via 10.1.3.1
  ip route replace 10.1.5.0/30 via 10.1.4.2
  ip route replace 10.1.6.0/24 via 10.1.4.2
'

# R4, between VyOS-2 and A2. eth0 VyOS-2, eth1 A2. Default back at VyOS-2, plus the
# permanent /32 that hands the forged identity down to A2.
docker exec "$(n R4)" sh -c '
  ip addr replace 10.1.5.2/30 dev eth0
  ip addr replace 10.1.6.1/24 dev eth1
  ip link set eth0 up; ip link set eth1 up
  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  ip route replace default via 10.1.5.1
  ip route replace 10.1.1.10/32 via 10.1.6.10
'

# A1, the attacker behind the hardened FW1. Owns 10.1.1.10 for real, this is the
# identity we forge. Default out through R1.
docker exec "$(n A1)" sh -c '
  ip addr replace 10.1.1.10/24 dev eth0
  ip link set eth0 up
  ip route replace default via 10.1.1.1
'

# A2, the attacker behind the weak FW2. Real address 10.1.6.10, plus 10.1.1.10 as a
# spare so its kernel stack can answer as A1 during phase 2. Default out through R4.
docker exec "$(n A2)" sh -c '
  ip addr replace 10.1.6.10/24 dev eth0
  ip addr replace 10.1.1.10/32 dev eth0
  ip link set eth0 up
  ip route replace default via 10.1.6.1
'

# Server, the target. Its link is on eth1 in this project, not eth0. Default back
# through R2.
docker exec "$(n Server)" sh -c '
  ip addr replace 10.1.0.10/24 dev eth1
  ip link set eth1 up
  ip route replace default via 10.1.0.1
'

echo "Phantom desync lab configured (static routing)."
echo "Reach check, both should answer once VyOS-1 and VyOS-2 have their configs:"
docker exec "$(n A1)" ping -c2 -W2 10.1.0.10 >/dev/null 2>&1 && echo "  A1  -> Server OK" || echo "  A1  -> Server FAIL (check VyOS-1)"
docker exec "$(n A2)" ping -c2 -W2 10.1.0.10 >/dev/null 2>&1 && echo "  A2  -> Server OK" || echo "  A2  -> Server FAIL (check VyOS-2)"
