FROM debian:12-slim

# tshark asks an interactive setuid question on install; pre-answer it so the
# build doesn't hang, and force the noninteractive frontend.
ENV DEBIAN_FRONTEND=noninteractive
RUN echo "wireshark-common wireshark-common/install-setuid boolean false" | debconf-set-selections

# --- Tools shared by every node role in the baseline lab ---
# nftables      : the firewall being tested (the thing we try to trick)
# conntrack     : read the firewall's connection-state table (how we prove the desync)
# iproute2      : the 'ip' command for addresses/routes; 'ss' for socket state
# iputils-ping  : reachability checks
# traceroute    : hop-count verification before trusting any TTL/hop-limit math
# tcpdump/tshark: packet captures (what reached the firewall vs the real endpoint)
# python3 +     : build the custom short-TTL / short-hop-limit packets (the attack)
#   python3-scapy
# procps/nano   : general usability
RUN apt-get update && apt-get install -y --no-install-recommends \
    nftables \
    conntrack \
    iproute2 \
    iputils-ping \
    traceroute \
    tcpdump \
    tshark \
    python3 \
    python3-scapy \
    procps \
    nano \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Keep the container alive so GNS3 can attach a console; all config is applied
# at runtime (see phantom-config.sh / phantom-roles.sh) because Docker nodes
# lose in-memory network state on every restart.
CMD ["sleep", "infinity"]
