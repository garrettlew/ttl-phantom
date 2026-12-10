# Baseline lab: nftables stateful-firewall desynchronization (GNS3)

**Command reference:** exact `ip addr`/`ip route` setup, the firewall ruleset, verification,
attack, persistence, and Suricata-defense commands live in **`set-up.md`**. This file holds the
research narrative, the topology, the architectural decisions, and the findings. Read both together.

This is the **nftables baseline** half of the team's TTL/hop-limit firewall-state-desync study
(sibling to `../pfsense-lab`, which does the pf engine). Same threat model, different firewall
engine, plus an inline-IDS (Suricata) defense experiment.

## Research goal
Replicate and extend prior work (the "phantom/ghost" line; Ptacek & Newsham 1998 for the IDS
insertion angle) on tricking a stateful firewall into acting on TCP packets the real endpoint never
receives. A crafted packet is given a TTL (IPv4) / hop-limit (IPv6) tuned to reach the firewall and
be processed, then expire one hop later — before reaching the real server. Because the firewall acts
on a packet the server never sees, the firewall's view of the connection **desynchronizes** from
reality. We test this against **nftables** (the Linux netfilter engine), across packet types and
both IP versions, and then ask the follow-up question: **does adding an inline reassembling IDS
(Suricata) on the same path stop the one variant nftables is blind to (data insertion)?**

Contributions of this folder: (a) nftables as a firewall target the prior paper left as future work,
(b) a systematic matrix across variant x source x IPv4/IPv6 x TTL, measured from packet captures,
(c) persistence measurement of the phantom state, (d) the Linux-side **reassembly defense** (Suricata
inline), the counterpart to pfSense's `scrub reassemble tcp`.

## Local environment
- **Windows 11** host running the official **GNS3 VM on Hyper-V** (GNS3 2.2.61).
- GNS3 VM OS: Ubuntu; runs the Docker daemon the lab nodes live in.
- SSH into the VM: `ssh gns3@<VM-IP>` (password `gns3`). The VM's IP changes on each boot — read it
  off the VM console splash, or GNS3 Servers Summary.
- GNS3 "Action on close" = keep the VM running, so nodes persist across GUI restarts.
- Scripts live on the VM at `/opt/gns3/` (persistent disk). The container root filesystem and
  `/home/gns3` do **not** survive a VM reboot — keep anything important on `/opt` (or in this repo).

## Key architectural facts (don't re-litigate)
- All 7 nodes are **Docker containers** built from one image, `phantom-node` (see `Dockerfile`):
  Debian 12 + nftables, conntrack, iproute2, tcpdump, tshark, python3, scapy.
- The "routers" (R1, R2) and the firewall (FW) are just Linux nodes with `ip_forward=1`; any Linux
  stack decrements TTL/hop-limit correctly on forward, so no router appliance is needed.
- **IPs are NOT persistent across container restart** (no network daemon in the minimal image) —
  re-run `phantom-config.sh` + `phantom-roles.sh` after any node Stop. See `set-up.md`.
- GNS3 starts its Docker nodes with all capabilities, so `NET_ADMIN`/`NET_RAW` are already present.

## Topology — BUILT, VERIFIED, ATTACK + DEFENSE CONFIRMED (IPv4 and IPv6)
```
            AttackerC                 AttackerS
                |                         |
   Client ---- R1 ----(FW: nftables)---- R2 ---- Server
   (eth0)   (router)   (firewall)      (router)  (eth1)
```
7 nodes: Client, R1, FW, R2, Server, AttackerC, AttackerS. Path Client->R1->FW->R2->Server is
**3 routed hops** (R1, FW, R2), so **TTL=3 / hop-limit=3** is the desync value: it passes the FW and
expires at R2, one hop short of the Server. AttackerC sits on R1 (client side), AttackerS on R2
(server side); each spoofs the client/server source address so the firewall attributes the phantom
to a legitimate host. Full addressing is in `set-up.md`.

## Scope / assumptions (state these in the writeup)
- Single stateful **nftables** firewall, **default-drop** forward policy (allow established/related +
  new HTTP to the server; log the rest). Ruleset = `phantom-roles.sh`.
- **NAT disabled** (pure forwarding) — same assumption as the prior paper.
- **Reverse-path filtering off on the routers** (`rp_filter=0`), so a spoofed-source packet from an
  attacker is forwarded. The firewall's own RPF can't catch this — it only sees its attached links.
  (A shared-segment layout, as in `pfsense-lab`, removes even the rp_filter dependency.)
- **No stream reassembly in nftables** — this is the whole point of the data-insertion result below.
- Desync **verdict is capture-based**: a case is a desync when the crafted packet is seen leaving the
  firewall but is NOT seen at the endpoint (`passed_fw AND NOT reached`), decided from `tcpdump`/
  `tshark`, not from sockets.

## Findings

### Baseline matrix (nftables) — see `results/baseline-sweep.csv`
72 cases (variant x source x IPv4/IPv6 x TTL 2/3/4), run twice with **identical** results
(`results/baseline-sweep-run2.csv`). TTL structure is universal: **TTL 2 = stopped at FW,
TTL 3 = DESYNC, TTL 4 = reaches server.** At TTL 3:

| Variant | IPv4 | IPv6 |
|---|---|---|
| **SYN** (phantom-open), AttackerC->Server | DESYNC | DESYNC |
| **SYN**, AttackerS->Client | stopped at FW (policy drops new inbound SYN) | stopped at FW |
| **RST** (phantom-close), AttackerC / AttackerS / both | DESYNC (both directions) | DESYNC (both directions) |
| **data** (insertion), any source | DESYNC* (packet-level) | DESYNC* (packet-level) |

\*data = the segment transits the firewall and dies before the server, so it registers as a
packet-level desync — but it is **not** a meaningful insertion against plain nftables, which does not
reassemble streams (there is no reconstructed stream to poison). That motivates the Suricata work.

**Controls:** TTL 4 = reaches the server (normal-traffic control); a new SYN from AttackerS to the
Client is dropped by policy (the firewall is genuinely enforcing, not a sieve). Legit HTTP returns
200 with the firewall conntrack marking the real flow `[ASSURED]`.

### Persistence — how long the phantom lives
Measured on the FW's own conntrack timeouts: **~120 s half-open** (SYN phantom; observed counting
down 119 -> 0 and expiring at ~120 s; `nf_conntrack_tcp_timeout_syn_sent=120`) and **5 days
established** (`..._established=432000`, observed as a live `ESTABLISHED` entry with a ~432000 s
countdown). The phantom lives as long as the firewall's idle timeout for whatever state it is in,
and an attacker can refresh it to extend that.

### Suricata inline IPS — two tests (see `results/suricata/RESULTS.md`)
Suricata 8.0.3 run inline (IPS) in the FW node's network namespace via `nsenter` + NFQUEUE
(`nft ... queue flags bypass to 0`). Plain nftables forwards the short-TTL data-insertion blindly — it
only tracks connection *state* via conntrack and never looks at the packet's TTL or payload bytes — so an
inline inspector is needed. We ran **two separate rules** through Suricata to show two different things.
Rules in `defense/phantom.rules`.

**Test 1 — Content / keyword rule** (`content:"PHANTOM-INSERT"`, sid 1000001)
- **What it tests:** whether an inline IPS can inspect packet **payload content** and drop on it — a
  capability the stateful nftables firewall does **not** have (nftables never looks at the bytes).
- **Result:** Suricata drops the inserted segment (`fast.log` sid 1000001); legit HTTP still returns **200**.
- **Reading:** a **capability demonstration**, and intentionally a bit **circular** — we planted the
  `PHANTOM-INSERT` marker ourselves and then matched it. So it proves the IPS can see and act on payload,
  but it is **not** the real defense. (In the real world the content rule would carry a signature of
  actual malicious content.)

**Test 2 — TTL-limit rule** (`ttl:<4`, i.e. **TTL ≤ 3**, sid 1000003)
- **What it tests:** the real, principled defense — drop the short-TTL desync packet on its **actual
  anomaly**: a TTL too low to ever reach the server. **No payload knowledge needed.**
- **Why that threshold:** the server is 2 hops past the FW, so the crafted TTL=3 desync packet arrives at
  the FW at **TTL 2** (< 4 → dropped), while legit client traffic arrives at **TTL 63** (not < 4 → passes).
- **Result:** run **alone**, this rule drops the attack (`ttl-defense-fast.log` sid 1000003), sweep
  `passed_fw=False`; legit HTTP still returns **200**.
- **Reading:** the **real, non-circular defense** — it keys on the attack's mechanism, not a planted
  marker. The Linux analog of pfSense/pf `scrub`'s TTL normalization.

**Note on reassembly:** TCP stream **reassembly** is relevant to a *separate* result — the
insertion/evasion in **alert** mode (`defense/phantom-ids-evasion.sh`), where Suricata reassembled and
saw the inserted segment **3×** while the server never received it (`reached=False`) = the classic
Ptacek–Newsham (1998) insertion. Reassembly is **not** what drives the Test-1 drop.

**Takeaway:** nftables is blind to the data-insertion (state only). **Test 1** shows an inline IPS *can*
inspect content; **Test 2** is the defense that matters — dropping packets whose TTL is too low to reach
the server.

## How to run
1. Build the image + topology, then apply addressing and the firewall: see `set-up.md`.
2. Baseline attack sweep: `python3 phantom-sweep.py` (all variants) — writes a results CSV + pcaps.
3. Persistence: see `set-up.md`.
4. Suricata defense: `defense/phantom-ids-inline.sh` (inline drop), `defense/phantom-ids-evasion.sh`
   (insertion demo), `defense/phantom-ids-cleanup.sh` (restore baseline). Rules in `defense/phantom.rules`.

## Honesty notes
- The data-cell "DESYNC" is packet-level only against nftables (see above) — do not report it as
  nftables being fooled by the inserted content.
- Suricata was run as a host process in the FW's netns (not installed in the Debian container) because
  the GNS3 VM hands containers Ubuntu packages that don't match Debian 12; functionally inline either way.
- In the insertion demo an extra server-side tcpdump captured nothing; the authoritative "server never
  received it" evidence is the sweep's own endpoint capture (`reached=False`).
