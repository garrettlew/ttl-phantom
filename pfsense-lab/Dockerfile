FROM python:3.11-slim

# tshark asks an interactive "allow non-root capture?" question on install.
# Pre-answer it and force the noninteractive frontend so the build doesn't hang.
ENV DEBIAN_FRONTEND=noninteractive
RUN echo "wireshark-common wireshark-common/install-setuid boolean true" | debconf-set-selections

# --- Networking + diagnostic tools shared by every node role ---
# iproute2        : 'ip' command, used by router nodes for forwarding/routes
# iputils-ping    : basic connectivity checks
# traceroute      : hop-count verification before trusting any TTL math
# tcpdump         : quick raw captures
# tshark          : readable, decoded captures (TTL/flags/seq) + .pcap export
# netcat-openbsd  : real TCP connections for baseline/control tests
# nftables        : optional, mainly for router nodes to suppress ICMP
#                   Time-Exceeded replies toward the real spoofed endpoint,
#                   and for later anti-spoofing/egress-filtering experiments
# curl/wget/less  : general usability
RUN apt-get update && apt-get install -y --no-install-recommends \
    iproute2 \
    iputils-ping \
    traceroute \
    tcpdump \
    tshark \
    netcat-openbsd \
    nftables \
    net-tools \
    procps \
    nano \
    curl \
    wget \
    less \
    && rm -rf /var/lib/apt/lists/*

# Scapy: the packet-crafting engine for custom TTL (IPv4) / Hop Limit (IPv6)
RUN pip install --no-cache-dir scapy

WORKDIR /opt/lab

# Starter packet-crafting script, included so you're not writing this
# from scratch inside a VM console
COPY spoof_syn.py /opt/lab/spoof_syn.py
RUN chmod +x /opt/lab/spoof_syn.py

ENV PYTHONUNBUFFERED=1

# Drop into an interactive shell so GNS3's console can attach to it;
# you'll run ip/tcpdump/nc/spoof_syn.py manually per node's role.
CMD ["/bin/bash"]
