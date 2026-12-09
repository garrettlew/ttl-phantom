# Project: Firewall State-Fabrication Research Lab (GNS3)

**Command reference:** exact `ip addr`/`ip route` commands, pfSense config, verification commands, attack commands, and the `config.xml` edit procedure for both IPv4 and IPv6 now live in **`set-up.md`**, organized per-protocol. This file holds the research narrative, architectural decisions, and the hard-won lessons/gotchas — read both together when rebuilding or extending the lab.

## Research goal
Replicate and extend prior work (Wang et al.; SymTCP; Verma & Gajjala — **note: Ghost Handshake.pdf file**) 
on tricking stateful firewalls into recording phantom TCP connections. 
Two cooperating spoofing "attackers" near the real client and real
server send forged SYN / SYN-ACK packets with a TTL (IPv4) or Hop Limit (IPv6)
tuned to survive just long enough to reach the firewall and create a state-table
entry, then expire one hop later — before ever reaching the real endpoint. The real
client/server never see the forged traffic and never send a RST, so the firewall's
state stays wrong indefinitely.

Two attacks this enables: (1) **state fabrication** — fake an established
connection; (2) **residual-censorship weaponization** — trick a firewall into
blocking a victim IP it never actually misbehaved from.

Research contributions beyond prior work: (a) direct IPv4-TTL vs IPv6-HopLimit
comparison, (b) testing whether this still works against production-grade
firewalls/realistic deployments, not just a lab toy.

## Local environment
- **Intel Mac** (important: Intel, not Apple Silicon — this matters for GNS3/VMware
  compatibility, Intel is the easier/more-supported path).
- **VMware Fusion** running the official x86 **GNS3 VM** (download from
  gns3.com/software/download-vm — there is no official ARM build; irrelevant anyway
  since this is an Intel Mac).
- GNS3 VM specs: 4 vCPU / 8192MB RAM allocated in Fusion.
- GNS3 VM OS: Ubuntu, runs Docker daemon + QEMU/KVM internally.
- GNS3 VM SSH access: `ssh gns3@<VM-IP>` (default password `gns3`; check if
  changed). Find VM IP via its own console splash screen or GNS3 Preferences > GNS3
  VM.
- GNS3 preferences: "Enable the GNS3 VM" turned on, engine = VMware Fusion. Action
  on GNS3 close = "Keep running" (so nodes persist across GUI restarts).
- Side Channel Mitigations disabled on the GNS3 VM in Fusion (VM > Settings >
  Advanced) for performance — reasonable since this is a single-user lab, not a
  multi-tenant host.
- QEMU image storage path on the VM: `/opt/gns3/images/QEMU/`

## Key architectural facts (don't re-litigate these)
- GNS3 node types in use: QEMU VMs (pfSense), Docker containers (everything else),
  Ethernet switches.
- qcow2 disk files are **sparse** — "100GB" is just a cap, real usage stays tiny
  until data is written. Not a storage concern.

## pfSense setup — current status & hard-won lessons
**Prereq connectivity test: passed.** Built two temporary lab-toolbox nodes
(test-client `192.168.1.10/24` on LAN, test-server `10.0.0.2/24` on WAN;
pfSense LAN `192.168.1.1`, WAN `10.0.0.1`), sent a message through with `nc`,
confirmed both-direction `ESTABLISHED` state entries via `pfctl -s state`.
Confirms pfSense's state tracking works as expected before building the full
topology. Those throwaway test IPs are long superseded — see `set-up.md` for the
real addressing plan.

**Decision: build the QEMU VM template manually, NOT via GNS3's "Install an
appliance" wizard or importing a `.gns3a` file.** The wizard/import path validates
your ISO against a hardcoded list of known versions (exact MD5 + filesize) baked
into the template; pfSense CE 2.7.2 isn't in that list, causing checksum-mismatch
warnings, and clicking "accept anyway" has reliably led to corrupted/incomplete
template state. Manual QEMU template creation avoids this system entirely and is
the proven path forward.

**Current manual pfSense QEMU template settings:**
- QEMU binary: `/usr/bin/qemu-system-x86_64` (default, correct for x86_64 FreeBSD)
- RAM: **2048MB** (not the 256MB default — too low, likely caused earlier failures)
- Console type: **VNC** (not telnet — pfSense boots to a VGA-style console, telnet
  would show nothing)
- HDA (disk image): `empty100G.qcow2`
- CD/DVD: `pfSense-CE-2.7.2-RELEASE-amd64.iso`
- Network: 6 adapters, type **e1000** (best FreeBSD driver compatibility)
- Boot priority: now **HDD** (switched over once install was verified complete)
- Disk interface: default `ide` (left as-is, safest/most compatible for the
  installer)
- Credentials once installed: `admin` / `pfsense`
- Default LAN port is `em1`

**VNC via macOS Screen Sharing doesn't work with QEMU.** Known
compatibility bug (connects then hangs, unrelated to any password). **Fix: use
RealVNC Viewer** (or TigerVNC) instead, connecting directly to `<GNS3-VM-IP>:<port>`.
Find the actual port via node right-click > "Show node information" — look for
`Console is on port XXXX and type is vnc` (commonly 5900-range; don't confuse with
the separate `port 80` shown, which is GNS3's own internal API port, not VNC).

**Always extract `.gz` files before use** — pfSense ships as
`pfSense-CE-2.7.2-RELEASE-amd64.iso.gz`; must `gunzip` before attaching as CD/DVD.
Use the **legacy offline ISO** from Netgate's own archive mirror
(`https://atxfiles.netgate.com/mirror/downloads/`) rather than the newer "Netgate
Installer," which requires live internet access during install and hurts
reproducibility. This mirror is confirmed legitimate (Netgate's own ASN/IP block,
referenced by Netgate staff on their own forum).

## Reusable Docker image: "lab-toolbox"
One shared image used (via cloning) for all 6 non-firewall nodes: Client, Server,
AttackerA, AttackerB, RouterA, RouterB. Build happens **inside the GNS3 VM** (not
Mac) via SSH, since that's where GNS3's Docker daemon lives. Files transferred to
VM via `scp` (reliable method, proven to work for this).

**Dockerfile:**

**spoof_syn.py** (crafts one TTL/HopLimit-limited spoofed TCP packet per
invocation; chain calls for SYN → SYN-ACK → ACK to build a fake handshake; supports
`--v6 --hlim N` for the IPv6 side, confirmed working):

**Build command (on VM, in the directory with both files):**
`docker build -t lab-toolbox .` (use `sudo` if permission denied on the Docker
socket). Then register in GNS3: File > New Template > Docker containers > New
image > type `lab-toolbox`.

**Node template settings for lab-toolbox:**
- Start command: `bash`
- Console type: `telnet`
- Adapters: 2 (routers need both; Client/Server/Attacker nodes just leave the 2nd
  unconnected, or set to 1 per-node if you want it tidy)
- No environment variables needed (ENV vars are already baked into the Dockerfile)
- **Capability note — confirmed, no action needed:** `docker inspect --format
  '{{.HostConfig.CapAdd}}'` on a running lab-toolbox node shows `[ALL]`. This is
  **GNS3's own behavior** (it starts all its Docker containers privileged, with
  every capability added), not a Docker default — plain `docker run` would only
  grant a limited default set. `NET_ADMIN` (routes/forwarding) and `NET_RAW`
  (Scapy/ping) are both already present on every node with zero extra
  configuration.
- IPs are NOT persistent across container restart — must be set manually each
  boot via `ip addr add ... dev eth0` / `ip route add default via ...` (no network
  config daemon in this minimal image). This applies equally to IPv4 and IPv6
  addressing — see `set-up.md` for the full command set per protocol.

## Firewall choice & comparison plan
- **Primary: pfSense CE** (IPv4 and IPv6 both confirmed working, see below) — most community documentation, free/no signup.

## Full experiment topology — **BUILT, VERIFIED, AND ATTACK CONFIRMED WORKING (IPv4 AND IPv6)**
![pfsense-lab-topology](images/pfsense-lab-topology.jpg)
```
[Client]---+
           |--(SwitchA)--[RouterA]---(link)---[pfSense LAN]
[AttackerA]+                                        |
                                                  pfSense
                                                     |
[Server]---+                          [pfSense WAN]---(link)---[RouterB]--(SwitchB)--+
           |                                                                          |
[AttackerB]+--------------------------------------------------------------------------+
```
9 nodes total: Client, AttackerA, RouterA, SwitchA, pfSense, RouterB, SwitchB,
Server, AttackerB. **SwitchA/SwitchB are plain GNS3 Ethernet switch nodes** (no
IP, no template, built-in node type) — needed because Client+AttackerA (and
Server+AttackerB) must share one LAN segment/subnet, which a router's single
interface can't do alone. This also happens to be a faithful model of a real
router's internals (most routers are an L2 switch chip + L3 routing function
bolted together) and matches the threat model in prior literature (attacker
co-located with the victim on the same local segment).

**Stated assumption/limitation:** RouterA/RouterB do no ingress/source-address
filtering (BCP38/uRPF) on these segments — a configuration choice, not a
platform limitation (the `lab-toolbox` image has `nftables` available if this
is ever tested). This matters because pfSense's own anti-spoofing (see below)
cannot catch this regardless of how AttackerA/Client are wired — only a router
with ingress filtering sitting closer to the attacker could.

- RouterA/RouterB = lab-toolbox Docker nodes with `ip_forward=1` (IPv4:
  `net.ipv4.ip_forward`; IPv6: `net.ipv6.conf.all.forwarding` — set both if
  running both experiments on the same node boot) + static routes (no need for a
  dedicated router appliance — any Linux IP stack decrements TTL/HopLimit
  correctly on forwarding).
- **Subnet plan (deliberately split by trust boundary, not a single uniform
  range)** for both IPv4 and IPv6 — everything on pfSense's LAN side stays in
  one prefix family, everything on the WAN side in another, so LAN-side vs.
  WAN-side traffic is visually unambiguous at a glance in `tcpdump`/`tshark`/
  `pfctl -s state` output, and mirrors the actual trust-boundary asymmetry
  (LAN-initiated vs. WAN-facing default-deny) that the experiment studies. Full
  address tables for both protocols are in `set-up.md`.
  - IPv4 point-to-point links use `/30`s (only two hosts per link).
  - **IPv6 point-to-point links use `/64`s, not `/127`s** — `/127` was tried
    first to mirror the `/30` pattern, but `::1`/`::2` straddle a `/127`
    subnet boundary (valid pairs are `::0`/`::1`, `::2`/`::3`, not `::1`/`::2`),
    which caused `RTNETLINK answers: No route to host` on the route-add. `/64`
    avoids the parity pitfall at the cost of "wasting" address space nobody
    cares about in a lab.
- Static routes needed at every hop (RouterA, RouterB, and pfSense itself) since
  no dynamic routing protocol is used — deterministic hop count matters for
  TTL/HopLimit math. Exact routes are in `set-up.md`; both protocols use the
  same 3-routed-hop topology (RouterA → pfSense → RouterB) so the same TTL=3 /
  HLIM=3 math applies to both.
- **Outbound NAT: confirmed disabled** (IPv4 — switched to Manual mode via
  console shell edit of `/cf/conf/config.xml`, `<nat><outbound><mode>` set to
  `disabled`, applied with `/etc/rc.filter_configure`, verified via
  `pfctl -s nat` showing no active `nat on ...` translation line). Needed
  because default NAT rewrites source IPs/ports, which breaks the spoofing
  premise — see prior discussion for the nuance that NAT doesn't fully block
  the attack even when left on, it just adds an unpredictable NAT-assigned
  port AttackerB would need to brute-force. **IPv6 has no equivalent NAT by
  default** (no NAT66/NPt was configured) — confirmed via `pfctl -s nat`
  showing nothing IPv6-related.
- TTL=3 / HLIM=3 math confirmed correct for this topology: 3 routed hops
  (RouterA → pfSense → RouterB) between the attacker and Server for both
  protocols; packet dies at RouterB, one hop short of Server.
- Why the attack isn't blocked by default pfSense rules: once a state entry
  exists (from the fake SYN), return traffic matching that state (the fake
  SYN-ACK) is treated as established-connection traffic, not a new inbound
  connection — default-deny-inbound-on-WAN doesn't apply to it. This is the
  core mechanism being studied, and it held for both IPv4 and IPv6.
- Known side effect: the real Client will receive an unsolicited ICMP error
  from RouterB (since the spoofed source IP is the real Client's) — IPv4:
  "Time Exceeded" (type 11); IPv6: "Time Exceeded" (type 3, code 0) — same
  semantic, different protocol number. Expected, harmless, worth noting in
  methodology/limitations.

## Verification plan — **COMPLETED for both IPv4 and IPv6**
1. ✅ Standalone pfSense test (prereq test, see above) — passed.
2. ✅ Full topology built, connectivity verified end-to-end (`ping`/`traceroute`,
   and IPv6 equivalents `ping6`/`traceroute6`), hop count confirmed exactly 3
   routed hops before Server for both protocols.
3. ✅ Real `nc` connection Client→Server end-to-end (both protocols, `nc -6` for
   v6 — flag syntax varies by `nc` build, see `set-up.md`) — works, confirmed
   both-direction `ESTABLISHED` states with real (non-NAT'd) IPs.
4. ✅ **Spoofing attack test — succeeded for both protocols.** Exact commands in
   `set-up.md`. Observed via `pfctl -s state` on pfSense: state progressed
   `SYN_SENT:CLOSED` → `ESTABLISHED:SYN_SENT` → `ESTABLISHED:ESTABLISHED` —
   a fully phantom established connection, with the real Client and Server
   never involved. IPv6 result matches IPv4 exactly (HLIM=3 in place of TTL=3).
5. ✅ **Negative control test — confirms the TTL/HopLimit trick is what makes it
   work, for both protocols.** Same 3 commands but with `--ttl 64` / `--hlim 64`
   (packets actually reach the real endpoints): the real Server replies for
   real, the real Client receives an unsolicited SYN-ACK it never asked for
   and fires back a real RST immediately. State table shows
   `TIME_WAIT:TIME_WAIT` (teardown) almost instantly, in sharp contrast to the
   TTL=3/HLIM=3 run's clean path to `ESTABLISHED:ESTABLISHED`. This is the core
   comparison result: **TTL/HopLimit-limited spoofing succeeds; unlimited
   spoofing is self-defeating because the real endpoints tear it down.**
   **Important for a clean run:** have a real listener up on Server
   (`nc -l 4444` / `nc -6 -l 4444`) before the negative control — without one,
   the real Server's closed-port RST to AttackerA's now-reaching spoofed SYN
   is a second, unrelated teardown event that muddies the `pfctl -s state`
   picture you're trying to capture.
6. ✅ IPv6 (`--v6 --hlim 3`) done — core IPv4-vs-IPv6 comparison result in hand
   for both the attack and the negative control.

## Build & verification gotchas
- **pfSense's default LAN rule does NOT cover routed subnets behind a router —
  only the interface's own directly-connected subnet.** The default "allow LAN
  to any" rule's source is the `LAN net` alias, which only matches pfSense's
  own LAN interface subnet, NOT the routed ClientLAN subnet one hop further out
  via RouterA. Traffic was silently hitting the implicit default-deny until
  this was found via `tail -f /var/log/filter.log` while pinging. **Fix
  applied:** changed the rule's source to `any` (simplest for a closed lab)
  rather than narrowing it to a specific address, to avoid accidentally
  breaking traffic from pfSense's own link subnet.
- **The same rule was also IPv4-only by Address Family, which silently broke
  all IPv6 traffic even after the source-`any` fix was in place.** pfSense's
  auto-generated default rule doesn't cover IPv6 unless you explicitly set its
  Address Family to IPv4+IPv6 (or add a parallel IPv6 rule). Same
  `tail -f /var/log/filter.log` diagnostic approach caught it. Worth checking
  this explicitly any time a routed-subnet rule fix is applied for one
  protocol — it's easy to fix it for IPv4 and forget IPv6 needs the same rule
  to also cover it, or vice versa.
- **No default "allow" rule exists for WAN — by design, not a bug.** Only LAN
  gets a default-allow rule. This doesn't block the experiment though: return
  traffic (real or spoofed SYN-ACK) matches the **state** created by the
  LAN-side SYN and bypasses WAN rule evaluation entirely — this state-matching
  bypass *is* the core mechanism being studied, for both protocols. WAN's
  optional "Block private networks"/"Block bogon networks" checkboxes are
  irrelevant for the same reason.
- **pfSense's anti-spoofing (uRPF) does not and cannot catch this.** It only
  validates "does the routing table's interface for this source match the
  interface the packet arrived on" — and for both attackers, the answer is
  yes (their spoofed source subnets are legitimately routed via the interface
  they arrive on). This holds true regardless of whether AttackerA shares
  Client's subnet or sits on a separate subnet behind RouterA — pfSense has no
  visibility into what happens on RouterA's side at all. Only RouterA itself
  (closer to the attacker) could ever catch this, and it isn't configured to.
  Applies identically to IPv6.
- **pfSense static routes require named Gateway objects, not raw IPs** — more
  involved to hand-edit in `config.xml` than the NAT toggle was (need to add
  `<gateway_item>` blocks too, not just a `<route>`). For quick/temporary
  routing during testing, `route add -net <subnet> <next-hop>` (IPv4) or
  `route add -inet6 <prefix> <next-hop>` (IPv6) from the Shell is much simpler
  — kernel-level, takes effect immediately, but **does not persist across a
  pfSense reboot** (unlike config.xml-saved settings).
- **Manually editing `config.xml` requires clearing the config cache, not just
  reloading.** `rc.filter_configure` (or `rc.reload_all`) doesn't itself
  re-read `config.xml` from disk — it operates on whatever's already loaded
  into memory, which is populated from `/tmp/config.cache` if that file
  exists, stale or not. The documented procedure (confirmed against Netgate's
  own docs) is: validate the XML (`xmllint --noout`), back up the file,
  `rm /tmp/config.cache`, *then* reload (`/etc/rc.filter_configure` for a
  rules-only change, `/etc/rc.reload_all` for anything touching
  interfaces/routes too). Skipping the cache-clear step silently keeps the old
  rules active even though the on-disk file is correct — this bit us on the
  IPv6 Address Family fix above before the cache-clear was added to the
  routine.
- **Console "Set interface IP" wizard:** leave the upstream gateway prompt
  blank for both LAN and WAN — explicit static routes are used instead for
  deterministic, documented routing (matches the no-dynamic-routing design).
- **GNS3 Suspend = pause, not shutdown** (`docker pause` / QEMU CPU freeze) —
  preserves everything (IPs, routes, pf state table) with zero loss. **Stop**
  is a real shutdown: Docker nodes lose all manually-set IPs/routes/forwarding
  (new network namespace on next start, nothing persisted, for both IPv4 and
  IPv6 addressing) — pfSense keeps anything saved via `write_config`/console
  wizard (survives fine) but loses anything kernel-only (manual `route add`,
  the live pf state table).
- **VMware Fusion has a documented history of mishandling host sleep** (VM
  crashes, Fusion losing track of the VM session). Reliable workaround: before
  closing the lid, explicitly suspend the GNS3 nodes you care about **and**
  explicitly suspend the GNS3 VM itself in Fusion — don't rely on lid-close
  sleep to handle either one automatically.
- **pf state table shows two lines per state — not request vs. reply.** Pf
  tracks each state via two internal keys ("wire" and "stack", used for NAT
  bookkeeping); with NAT off these are identical, so `pfctl -s state` prints
  what looks like two near-duplicate lines, both describing the direction that
  *created* the state. The reply direction doesn't get its own line — it's
  matched against the same bidirectional state, invisibly. Same behavior for
  IPv6 states.
- **Don't assume Docker node interface-to-link mapping (`eth0`/`eth1`) follows
  any convention — verify against the actual GNS3 wiring.** Assumed RouterB's
  `eth0` was the ServerLAN-facing interface and `eth1` was the pfSense link;
  actual wiring had it reversed. GNS3 assigns interface numbering by link/port
  order as dragged in the topology view, not by role. Confirm per-node via
  GNS3's "Show node information," or from inside the node by bringing up one
  interface at a time and checking `ip link` for which shows `LOWER_UP`.
  Caught this on RouterB during the IPv6 build — worth double-checking RouterA
  and the IPv4 nodes too rather than trusting the convention used in
  `set-up.md`.
- **`nc`'s flag syntax for IPv6/listen mode varies by build** — `netcat-openbsd`
  accepts `nc -6 -l 4444`; traditional/GNU netcat may need
  `nc -6 -l -p 4444`; `ncat` uses the openbsd-style form. Check `nc -h` on the
  actual container rather than assuming.
- **pfSense's default scrub does NOT include the documented countermeasure for
  this exact attack.** pf's `reassemble tcp` scrub option specifically exists
  to defeat TTL-limited state fabrication (holds connections to a TTL floor,
  the highest value seen; also randomizes TCP timestamps) — but it is *not*
  part of pfSense's default auto-generated ruleset, only a manually-added
  advanced option. Confirmed via successful attack above that it's inactive in
  this build. We added a custom
  `scrub ... reassemble tcp` rule and re-ran the attack (ipv6) to
  and showed the mitigation does not work. See the scrub experiment in set-up.md for details.

## NAT experiment (IPv4) — COMPLETED, attack succeeds via brute force
Outbound NAT does not prevent state fabrication. Enabled Manual outbound NAT
(Automatic mode would not have covered ClientLAN, since its route was only
ever added at the kernel level via shell `route add`, never saved into
pfSense's own config that Automatic NAT reads). With NAT on, pfSense
rewrites both AttackerA's source IP and source port on the way to WAN, so
AttackerB has to target pfSense's WAN address instead of the real Client IP,
and has to find the NAT-assigned source port rather than knowing it in
advance. Confirmed via `pfctl -st` and a measured send rate from AttackerB
(~1411 pps) that the full port range (1024-65535) can be swept in ~46s,
well inside pf's 120s `SYN_SENT` timeout - so a single blind sweep per
attempt is sufficient. Built `sweep_nat_port.py` to do this without any
privileged read of the firewall's state table, and the attack still reached
`ESTABLISHED:ESTABLISHED`. See the NAT experiment in set-up.md for the full
command sequence and config.xml edit.

## Not yet done
- (none currently - IPv4, IPv6, scrub mitigation, and NAT experiments are all complete)
