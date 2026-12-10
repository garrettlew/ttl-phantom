# Suricata inline-IDS defense — result (2026-12-08, TTL rule added 2026-12-09)

**Question:** does adding an inline IDS/IPS (Suricata) on the Linux/nftables path stop the
short-TTL **data-insertion** that plain nftables passes undetected? (The Linux counterpart to the
teammate's pfSense `pf scrub` defense.)

> **Read this first — what actually triggered the drop.** There are two drop rules and they are not
> equally meaningful:
> - **TTL-floor rule `ttl:<4` (TTL ≤ 3, sid 1000003) — the real defense.** It keys on the attack's
>   *mechanism*: a packet arriving at the FW with a TTL too low to legitimately reach the server (2 hops
>   away). It needs no knowledge of the payload, and run **alone** it drops the attack by itself. This is
>   the honest, non-circular result and the true analog of pf `scrub`'s TTL floor. Added 2026-12-09;
>   see "Part 1b" below.
> - **Content rule `content:"PHANTOM-INSERT"` (sid 1000001) — illustrative only.** It matches the
>   marker we ourselves planted in the insertion packet, so it is circular; it proves an inline IDS
>   inspects payload content that nftables ignores, but it is *not* the headline defense.
> Neither Part 1 rule is a "reassembly" mechanism. Reassembly is relevant to **Part 2** (the
> insertion/evasion: the IDS reassembles content the server never receives).

## Setup
- Same GNS3 lab, nftables baseline firewall (FW node), Debian 12.
- **Suricata 8.0.3** installed on the Ubuntu VM **host**, run **inline (IPS)** inside the FW node's
  network namespace via `nsenter -t <FW pid> -n suricata -q 0` (NFQUEUE mode), with TCP stream
  reassembly on.
- Wired in by inserting one rule at the top of the FW forward chain:
  `nft insert rule inet filter forward queue num 0 bypass` (bypass = never blackhole traffic).
- Detection rule (matches the data-insertion payload marker, action = drop in IPS mode):
  `drop tcp any any -> any 80 (msg:"PHANTOM-INSERT short-TTL data insertion"; content:"PHANTOM-INSERT"; sid:1000001;)`
- Running Suricata as a **host process in the FW's netns** sidesteps the Debian-vs-Ubuntu package
  mismatch that blocked installing it inside the container.

## Result — the flip (real, measured)

| | data-insertion (AttackerC, IPv4, TTL 3) |
|---|---|
| **BEFORE** (plain nftables) | `passed_fw=True, reached=False` → **DESYNC**: the inserted segment transits the firewall **undetected** (nftables doesn't reassemble/inspect content); server never gets it. |
| **AFTER** (Suricata inline) | `passed_fw=False` → **stopped at FW**. Suricata **detected and dropped** it. |

**Suricata's actual catch** (`fast.log`):
```
12/08/2026-23:07:37  [Drop] [1:1000001:1] PHANTOM-INSERT short-TTL data insertion [Priority: 3] {TCP} 10.0.1.1:41001 -> 10.0.4.2:80
```
`eve.json`: `action: blocked`, signature `PHANTOM-INSERT short-TTL data insertion`.

**Legit-traffic control:** normal Client→Server HTTP still returns **200** through Suricata — the IPS
does not block good traffic.

## Part 1b — TTL-floor rule (the honest defense, 2026-12-09)

The content rule above is circular (we planted `PHANTOM-INSERT`, then matched it). The real defense
keys on the attack's actual signature — an **implausibly low TTL** — so it needs no payload knowledge.

- **TTL arithmetic at the FW:** the server is 2 routed hops past the FW, so a packet must arrive at the
  FW with TTL ≥ 3 to reach it. The crafted desync packet leaves AttackerC at TTL 3 and arrives at the
  FW (one hop, R1) at **TTL 2**; legit client traffic (TTL 64) arrives at **TTL 63**. We use TTL ≤ 3
  (written `ttl:<4`, since Suricata has no `<=`); it catches the attack (TTL 2 < 4) and spares legit
  (TTL 63). The huge gap means any cutoff from 3 to 63 would separate them equally well.
- **Rule:** `drop ip any any -> any any (msg:"short-TTL desync packet dropped (ttl<=3 at FW)"; ttl:<4; sid:1000003; rev:2;)`
- **Result (real, measured — `ttl-defense-fast.log`):** run **alone** (no content rule), the TTL rule
  **fired and dropped** the attack (3 retransmits, all dropped):
```
12/09/2026-23:47:06  [Drop] [1:1000003:2] short-TTL desync packet dropped (ttl<=3 at FW) {TCP} 10.0.1.1:41001 -> 10.0.4.2:80
```
  The sweep reported `passed_fw=False` (stopped at FW). The TTL rule by itself is sufficient and
  non-circular — no payload knowledge required.
- **Legit-traffic control:** normal Client→Server HTTP still returned **200** — the `ttl:<5` rule does
  **not** touch legit traffic (TTL 63), confirming the threshold is correct.
- Cleanup removed the queue rule and stopped Suricata; FW verified back to clean baseline (0 queue rules).
- **IPv4 confirmed.** The `ttl` keyword is IPv4; the IPv6 hop-limit equivalent was not tested with this
  rule (the content rule catches both protocols).

## Takeaway for the paper/slides
- Plain **nftables** is blind to the data-insertion: it tracks connection *state*, not packet TTL or
  stream *content*, so the short-TTL segment passes it at the packet level (this is the baseline finding).
- An inline **IDS/IPS (Suricata)** on the same Linux/nftables path **catches and drops** exactly that
  segment. The strongest version of the defense drops on the **TTL anomaly** (a packet too short-lived to
  legitimately reach the server) — the Linux-side analog of pfSense's `scrub reassemble tcp` TTL floor.
- So the short-TTL desync works only against a device that forwards on *state alone*; a normalizer that
  enforces a TTL floor (scrub, or this Suricata rule) detects and stops it.

## Reproduce
On the VM (lab nodes green, baseline applied with `phantom-config.sh` + `phantom-roles.sh`):
1. BEFORE: `python3 /opt/gns3/phantom-sweep.py --variants data --sources ac --protos v4 --ttls 3` → DESYNC.
2. Inline Suricata: `sh /opt/gns3/phantom-ids-inline.sh` (starts Suricata on NFQUEUE 0, adds the bypass queue rule).
3. AFTER: `sh /opt/gns3/phantom-ids-after2.sh` → Suricata drops it (see `/tmp/suri-log/fast.log`).
4. Cleanup: `sh /opt/gns3/phantom-ids-cleanup.sh` (removes queue rule, stops Suricata, FW back to baseline).

## Evidence files (this folder)
- `suricata-fast.log` — the Drop alert line.
- `suricata-alerts.eve.json` — the Suricata EVE alert (action: blocked).

## Part 2 — the insertion/evasion (IDS sees what the server does not)

Re-ran with Suricata in **alert** mode (accept, not drop) to show the *attack* against the IDS, not just
the defense:

- **IDS view:** Suricata raised **3 alerts** — `[1:1000002] PHANTOM-INSERT reassembled by IDS {TCP} 10.0.1.1:41001 -> 10.0.4.2:80`. The short-TTL inserted segment entered the IDS's reassembled stream.
- **Server reality:** the sweep's endpoint capture reported `reached=False` — the server **never received**
  that segment (it expired at R2).
- **=> Divergence:** the inline IDS reassembled content the endpoint never saw. This is the classic
  **insertion** attack (Ptacek & Newsham 1998): an attacker can feed an IDS a different byte-stream than
  the server actually receives, to confuse or evade it. The TTL/hop-limit trick is one way to create that
  gap on a path the IDS and server share up to a point.

Together, Part 1 (drop) and Part 2 (alert) show both sides: the reassembling IDS **can** catch/drop the
insertion (defense), and the insertion **does** desync the IDS's view from the server's (why it matters).

## Caveats / honesty
- In Part 2 an extra server-side `tcpdump` add-on captured 0 packets (the in-container `-i any` background
  capture didn't work), so that specific line is not evidence; the authoritative proof the segment never
  reached the server is the sweep's own endpoint capture (`reached=False`).
- This is a **packet/segment-level** demonstration using a distinctive payload marker (`PHANTOM-INSERT`)
  and a content rule, proving Suricata (inline, reassembly on) sees and drops the inserted segment that
  nftables passes. A fuller "evasion" writeup could show a case where the inserted content changes
  Suricata's reassembled application-layer view vs the server's — a natural next refinement.
- Suricata ran as a host process in the FW's netns (not installed in the container) because of the
  host's Ubuntu/Debian package mismatch; functionally inline on the FW path either way.
