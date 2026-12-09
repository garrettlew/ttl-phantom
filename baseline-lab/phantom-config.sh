#!/bin/sh
n() { docker ps --format '{{.Names}}' | grep -m1 "GNS3\.$1\."; }
docker exec "$(n Client)" sh -c 'ip link set eth0 up
ip addr add 10.0.1.1/30 dev eth0; ip -6 addr add fd00:1::1/64 dev eth0
ip route add default via 10.0.1.2; ip -6 route add default via fd00:1::2'
docker exec "$(n R1)" sh -c 'for i in 0 1 2; do ip link set eth$i up; done
ip addr add 10.0.1.2/30 dev eth0; ip addr add 10.0.2.1/30 dev eth1; ip addr add 10.0.5.2/30 dev eth2
ip -6 addr add fd00:1::2/64 dev eth0; ip -6 addr add fd00:2::1/64 dev eth1; ip -6 addr add fd00:5::2/64 dev eth2
sysctl -w net.ipv4.ip_forward=1; sysctl -w net.ipv6.conf.all.forwarding=1
sysctl -w net.ipv4.conf.all.rp_filter=0; sysctl -w net.ipv4.conf.default.rp_filter=0
ip route add default via 10.0.2.2; ip -6 route add default via fd00:2::2'
docker exec "$(n FW)" sh -c 'ip link set eth0 up; ip link set eth1 up
ip addr add 10.0.2.2/30 dev eth0; ip addr add 10.0.3.1/30 dev eth1
ip -6 addr add fd00:2::2/64 dev eth0; ip -6 addr add fd00:3::1/64 dev eth1
sysctl -w net.ipv4.ip_forward=1; sysctl -w net.ipv6.conf.all.forwarding=1
sysctl -w net.ipv4.conf.all.rp_filter=0; sysctl -w net.ipv4.conf.default.rp_filter=0
ip route add 10.0.1.0/30 via 10.0.2.1; ip route add 10.0.5.0/30 via 10.0.2.1
ip route add 10.0.4.0/30 via 10.0.3.2; ip route add 10.0.6.0/30 via 10.0.3.2
ip -6 route add fd00:1::/64 via fd00:2::1; ip -6 route add fd00:5::/64 via fd00:2::1
ip -6 route add fd00:4::/64 via fd00:3::2; ip -6 route add fd00:6::/64 via fd00:3::2'
docker exec "$(n R2)" sh -c 'for i in 0 1 2; do ip link set eth$i up; done
ip addr add 10.0.3.2/30 dev eth0; ip addr add 10.0.4.1/30 dev eth1; ip addr add 10.0.6.2/30 dev eth2
ip -6 addr add fd00:3::2/64 dev eth0; ip -6 addr add fd00:4::1/64 dev eth1; ip -6 addr add fd00:6::2/64 dev eth2
sysctl -w net.ipv4.ip_forward=1; sysctl -w net.ipv6.conf.all.forwarding=1
sysctl -w net.ipv4.conf.all.rp_filter=0; sysctl -w net.ipv4.conf.default.rp_filter=0
ip route add default via 10.0.3.1; ip -6 route add default via fd00:3::1'
docker exec "$(n Server)" sh -c 'ip link set eth1 up
ip addr add 10.0.4.2/30 dev eth1; ip -6 addr add fd00:4::2/64 dev eth1
ip route add default via 10.0.4.1; ip -6 route add default via fd00:4::1 dev eth1
pkill -9 python3 2>/dev/null; sleep 1
echo aW1wb3J0IGh0dHAuc2VydmVyLCBzb2NrZXRzZXJ2ZXIsIHNvY2tldCwgdGhyZWFkaW5nLCB0aW1lCmggPSBodHRwLnNlcnZlci5TaW1wbGVIVFRQUmVxdWVzdEhhbmRsZXIKY2xhc3MgVDQoc29ja2V0c2VydmVyLlRocmVhZGluZ1RDUFNlcnZlcik6CiAgICBhbGxvd19yZXVzZV9hZGRyZXNzID0gVHJ1ZQogICAgZGFlbW9uX3RocmVhZHMgPSBUcnVlCmNsYXNzIFQ2KHNvY2tldHNlcnZlci5UaHJlYWRpbmdUQ1BTZXJ2ZXIpOgogICAgYWRkcmVzc19mYW1pbHkgPSBzb2NrZXQuQUZfSU5FVDYKICAgIGFsbG93X3JldXNlX2FkZHJlc3MgPSBUcnVlCiAgICBkYWVtb25fdGhyZWFkcyA9IFRydWUKczQgPSBUNCgoJzAuMC4wLjAnLCA4MCksIGgpCnM2ID0gVDYoKCc6OicsIDgwKSwgaCwgYmluZF9hbmRfYWN0aXZhdGU9RmFsc2UpCnM2LnNvY2tldC5zZXRzb2Nrb3B0KHNvY2tldC5JUFBST1RPX0lQVjYsIHNvY2tldC5JUFY2X1Y2T05MWSwgMSkKczYuc2VydmVyX2JpbmQoKTsgczYuc2VydmVyX2FjdGl2YXRlKCkKdGhyZWFkaW5nLlRocmVhZCh0YXJnZXQ9czQuc2VydmVfZm9yZXZlciwgZGFlbW9uPVRydWUpLnN0YXJ0KCkKdGhyZWFkaW5nLlRocmVhZCh0YXJnZXQ9czYuc2VydmVfZm9yZXZlciwgZGFlbW9uPVRydWUpLnN0YXJ0KCkKd2hpbGUgVHJ1ZToKICAgIHRpbWUuc2xlZXAoMzYwMCk= | base64 -d > /root/httpd.py; setsid python3 /root/httpd.py >/dev/null 2>&1 < /dev/null &'
docker exec "$(n AttackerC)" sh -c 'ip link set eth0 up
ip addr add 10.0.5.1/30 dev eth0; ip -6 addr add fd00:5::1/64 dev eth0
ip route add default via 10.0.5.2; ip -6 route add default via fd00:5::2'
docker exec "$(n AttackerS)" sh -c 'ip link set eth0 up
ip addr add 10.0.6.1/30 dev eth0; ip -6 addr add fd00:6::1/64 dev eth0
ip route add default via 10.0.6.2; ip -6 route add default via fd00:6::2'
echo "Phantom lab configured."
echo "--- IPv4 test (Client -> Server) ---"
docker exec "$(n Client)" ping -c2 10.0.4.2
echo "--- IPv6 test (Client -> Server) ---"
docker exec "$(n Client)" ping -6 -c2 fd00:4::2
