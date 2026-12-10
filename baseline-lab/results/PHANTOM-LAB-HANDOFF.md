# Phantom Lab — Progress & Results Handoff
_Single-firewall nftables TTL/hop-limit desync. Prepared 2026-11-30 for the slides-building thread._

## 1. What this project is
Demonstrating that a **stateful firewall can be desynchronized from the real endpoint** using
short-TTL (IPv4) / short-hop-limit (IPv6) crafted packets. A packet with TTL=3 is tracked by the
firewall but expires one hop before the server, so the firewall holds state for a connection the
server never received. Path: **Client → R1 → FW → R2 → Server** (each router decrements TTL by 1).

- **Your piece (DONE & VERIFIED):** the single-firewall **nftables** baseline, IPv4 + IPv6. This is
  the reference everything else is compared against.
- **Teammates:** one is testing **pfSense** (different state engine, `pf`); "Phoenix" is building a
  **two-firewall / dual-entrance** topology (asymmetric-path RST desync).

## 2. Infrastructure state (all working, all persistent)
- **Host:** Windows (KOKOBERRY). GNS3 2.2.61 + GNS3 VM on **Hyper-V** (not VirtualBox).
- **phantom-node image:** Debian 12 + nftables, conntrack, iproute2, tcpdump, tshark, python3, scapy.
  Loaded on the VM as `phantom-node:latest`. Survives reboots.
- **GNS3 project:** `phantom-lab` (7 nodes: Client, R1, FW, R2, Server, AttackerC, AttackerS;
  FW correctly in the middle). Lives at `C:\Users\monaz\GNS3\projects\phantom-lab`.
- **Setup scripts** on the VM's **persistent** `/opt/gns3/` disk (the root disk resets on reboot, `/opt` does not):
  - `phantom-config.sh` — addresses + routes + dual-stack (v4&v6) web server on Server.
  - `phantom-roles.sh` — nftables firewall policy on FW.
  - `phantom-sweep.py` — automated test-matrix runner.
  - `phantom-verify.sh`, `phantom-fulltest.sh` — manual check scripts.
- **Stability fix applied:** removed a Hyper-V Automatic Checkpoint and disabled auto-checkpoints,
  which had been resetting the VM disk. VM changes now persist.
- **Known quirk:** the GNS3 VM's IP changes on each boot (Default Switch DHCP), and GNS3 must be the
  one to start the VM (don't start it from Hyper-V Manager). Get a shell via the VM console's "Shell"
  or SSH to the IP shown on the console (user `gns3` / pw `gns3`).

## 3. Everyday routine to bring the lab up
1. Open GNS3 → open `phantom-lab` → green ▶ → wait for all seven nodes green.
2. In the VM shell: `sh /opt/gns3/phantom-config.sh` then `sh /opt/gns3/phantom-roles.sh`.

## 4. Verified results

### 4a. Manual baseline (file: `phantom-results-20261130-091254.txt` in Downloads)
- IPv4 + IPv6 connectivity: Client↔Server ping **0% loss**, TTL 61 (= 64 − 3 hops).
- Firewall ruleset loaded (policy drop; allow established + new HTTP to Server; log).
- Legit HTTP: **200** on both IPv4 and IPv6 (`[ASSURED]` in firewall conntrack).
- Desync proven: TTL=3 SYN → firewall `SYN_SENT [UNREPLIED]`, Server `NONE`, for **both v4 and v6**.

### 4b. Automated sweep (file: `phantom-sweep-20261130-192745\results.csv` + pcaps, in Downloads)
72 injections across SYN/RST/data × AttackerC/AttackerS/both × IPv4/IPv6 × TTL 2/3/4.
Verdict is made from packet captures (firewall egress vs endpoint), not from sockets.

**TTL structure (clean, as predicted):** TTL 2 = stopped at FW · **TTL 3 = DESYNC** · TTL 4 = reaches server.

COMPLETE matrix (re-run 2026-12-02 after fixing the test harness; 72 cases, 0 failures,
20 DESYNC). All cells below are at TTL 3 — the desync point. Every result is against **nftables**.

| Test (at TTL 3) | IPv4 | IPv6 |
|---|---|---|
| **SYN** AttackerC → Server | **DESYNC** | **DESYNC** |
| **SYN** AttackerS → Client | stopped at FW (policy drops new inbound SYN) | stopped at FW |
| **RST** AttackerC | **DESYNC** | **DESYNC** |
| **RST** AttackerS | **DESYNC** | **DESYNC** |
| **RST** both (coordinated) | **both sides DESYNC** | **both sides DESYNC** |
| **data** AttackerC / AttackerS / both | **DESYNC (packet-level)\*** | **DESYNC (packet-level)\*** |

**Headline findings for the baseline slides:**
- **TTL structure is universal:** TTL 2 = stopped at FW · TTL 3 = DESYNC · TTL 4 = reaches server.
- **SYN** (phantom-open): desyncs **client→server on IPv4 and IPv6**. Server→client SYN is dropped by
  firewall policy (a new inbound SYN to the client isn't allowed), so that direction stops at the FW.
- **RST** (phantom-close): desyncs **in both directions, on IPv4 and IPv6** — including server→client,
  which SYN can't do. This is the strongest result: a phantom-close tears down firewall state from
  either side while the real endpoint keeps the connection.
- **data** (insertion): the short-TTL data segment **transits the firewall and dies before the server**
  on IPv4 and IPv6, so it registers as a packet-level desync. See the caveat.

**\*data caveat (state this honestly):** the sweep's verdict is purely "packet passed the firewall but
did not reach the endpoint." A short-TTL data segment satisfies that, so it shows DESYNC. But that is a
**packet-level** result; it does **not** mean plain nftables was meaningfully fooled by the *inserted
payload*, because nftables does **not** do TCP stream reassembly — there is no reassembled stream to
poison. Data insertion only becomes a real attack against something that reassembles the stream (an
IDS like **Suricata/Snort**, or pf **scrub → reassemble tcp**). So report data as: "transits the
firewall undetected at the packet level; meaningful insertion requires a reassembling middlebox."

## 4c. Scope, assumptions & controls (state these on the slide)

**Conditions the baseline was run under (scope):**
- A **single stateful nftables firewall** (FW node), Linux netfilter engine.
- **NAT disabled** — pure forwarding, no address translation (same assumption as the prior phantom paper; NAT-on is future work / the pfSense lane).
- **Reverse-path filtering (rp_filter) disabled on the routers** (R1, R2). The attack needs the
  router to forward a packet whose source is spoofed as the client; on a shared segment this is free,
  here it's modeled by rp_filter=0. The firewall's own RPF is irrelevant — it only sees its
  directly-attached links.
- **No packet scrubbing / TCP stream reassembly** — nftables doesn't do it. That capability is exactly
  what the Suricata/Snort and pf-`scrub` work targets.
- **Path = 3 hops** (Client→R1→FW→R2→Server), so TTL/hop-limit **3** is the desync value. TTLs 2/3/4
  bracket it: 2 dies at the FW, 3 desyncs, 4 reaches the server.

**Controls (these make it a rigorous result, not just "packets passed"):**
- **Normal-traffic control:** TTL 4 = "reached" — without the short-TTL trick the packet arrives at the
  server, no desync. Plus legit HTTP returns **200** with conntrack **[ASSURED]** (v4+v6): the firewall
  forwards and tracks real connections correctly.
- **Firewall-is-enforcing control:** a new SYN from AttackerS→Client is **stopped at the FW** (policy
  drops it) at every TTL. This proves the firewall is a *working* stateful filter, not a pass-through —
  so the desync is a desync of a real firewall.
- **Firewall-side evidence:** nftables' own conntrack shows the phantom `SYN_SENT [UNREPLIED]` entry
  for the crafted flow while the server shows nothing (`phantom-results-20261130-091254.txt`). The
  desync is confirmed from the firewall's state table *and* independently from packet captures.

**Reproducibility (confirmed):** the full 72-case sweep was run twice independently (runs
`20261202-202027` and `20261202-210203`). The two runs are **identical cell-by-cell** — same 20 DESYNC,
same 20 reached, same 32 stopped-at-FW, same TTL-3 pattern in every case. The result is stable, not a
one-off.

## 5. Where the files are (in `C:\Users\monaz\Downloads`)
- `phantom-results-20261130-091254.txt` — manual v4+v6 verification.
- `phantom-sweep-20261130-192745\results.csv` — the 72-case sweep.
- `phantom-sweep-20261130-192745\pcaps.tgz` — packet captures.
- `phantom-sweep-20261130-192745\sweep-full.log` — sweep run log.
- Source docs from the team: `PHANTOM-SETUP-PARTS-1-4`, `Phantom Lab Steps 5-7`, `Phantom_Lab_Step_8`,
  `Phantom_Sweep_Explained` (PDFs), `phantom-sweep.py`.

## 6. Open items / next steps
- **Slides (your task):** baseline reference + background sections — content is in §1 and §4 above.
- **Optional harness fix:** threaded server → re-run to fill RST-v6 and data rows for a complete matrix.
- **Other firewalls on the roadmap** (from the Sweep doc): pfSense (in progress), **OPNsense** (second
  `pf` data point), **Suricata/Snort inline** (needed for the data-insertion variant to bite).
- **Note for Phoenix's 2-FW design:** sound overall; the make-or-break step is whether **FW2 forwards
  the spoofed RST** — a stateful firewall usually only passes a RST matching a tracked flow, so the
  priming SYN may need to look like a fuller handshake, not a lone SYN. Test that step first.
