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

docker exec "$(n R2)" sh -c 'for i in 0 1 2; do ip link set eth$i up; done
ip addr add 10.0.3.2/30 dev eth0; ip addr add 10.0.4.1/30 dev eth1; ip addr add 10.0.6.2/30 dev eth2
ip -6 addr add fd00:3::2/64 dev eth0; ip -6 addr add fd00:4::1/64 dev eth1; ip -6 addr add fd00:6::2/64 dev eth2
sysctl -w net.ipv4.ip_forward=1; sysctl -w net.ipv6.conf.all.forwarding=1
sysctl -w net.ipv4.conf.all.rp_filter=0; sysctl -w net.ipv4.conf.default.rp_filter=0
ip route add default via 10.0.3.1; ip -6 route add default via fd00:3::1'

docker exec "$(n Server)" sh -c 'ip link set eth1 up
ip addr add 10.0.4.2/30 dev eth1; ip -6 addr add fd00:4::2/64 dev eth1
ip route add default via 10.0.4.1; ip -6 route add default via fd00:4::1 dev eth1
nohup python3 -m http.server 80 >/dev/null 2>&1 &'

docker exec "$(n AttackerC)" sh -c 'ip link set eth0 up
ip addr add 10.0.5.1/30 dev eth0; ip -6 addr add fd00:5::1/64 dev eth0
ip route add default via 10.0.5.2; ip -6 route add default via fd00:5::2'

docker exec "$(n AttackerS)" sh -c 'ip link set eth0 up
ip addr add 10.0.6.1/30 dev eth0; ip -6 addr add fd00:6::1/64 dev eth0
ip route add default via 10.0.6.2; ip -6 route add default via fd00:6::2'

echo "Phantom lab configured."
