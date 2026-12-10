Author: Phoenix Long <pjlong@ucsc.edu>

# Phantom desync, two-firewall topology

Everything to bring your existing GNS3 project up and run the path-asymmetric
desync against the hardened FW1. It reuses your `docker exec` from the GNS3 VM
pattern, static routing only, no FRR. The idea: a flow is established *through*
FW1 so FW1 records it, then torn down by a spoofed RST that rides the weak FW2
path and never crosses FW1. End state, server closed and FW1 still ESTABLISHED.

Your nodes and links already match this, nothing in the `.gns3` needs changing
(the stray Docker `FW` node is left alone, it's just unused).

## Addresses

| Node | Interface | IP |
|---|---|---|
| A1 | eth0 | 10.1.1.10/24 (the forged identity) |
| R1 | eth2 / eth1 | 10.1.1.1/24 / 10.1.2.1/30 |
| VyOS-1 (FW1) | eth0 / eth1 | 10.1.2.2/30 / 10.1.3.1/30 |
| R2 | eth0 / eth1 / eth2 | 10.1.3.2/30 / 10.1.0.1/24 / 10.1.4.1/30 |
| Server | eth1 | 10.1.0.10/24 |
| VyOS-2 (FW2) | eth0 / eth1 | 10.1.4.2/30 / 10.1.5.1/30 |
| R4 | eth0 / eth1 | 10.1.5.2/30 / 10.1.6.1/24 |
| A2 | eth0 | 10.1.6.10/24 (+10.1.1.10/32 spare) |

## Files

- `gns3vm/phantom-config.sh` — addresses, static routes, forwarding. GNS3 VM shell.
- `gns3vm/phantom-roles.sh` — offload off, rp_filter off, A1 RST suppression. GNS3 VM shell.
- `gns3vm/phantom-attack.sh` — runs the whole attack in order with correct timing. GNS3 VM shell.
- `gns3vm/phase2_a2_transact.py`, `phase6_a1_scapy.py`, `phase7_a2_rst.py`, `server.py` — pushed into the nodes by `phantom-attack.sh`, or run by hand.
- `vyos/fw1-vyos.conf`, `vyos/fw2-vyos.conf` — console pastes for the two VyOS boxes.

## Bring-up

1. Copy the whole `gns3vm/` folder onto the GNS3 VM and `cd` into it. The three
   `.sh` scripts and the four `.py` files live together there, which is what lets
   `phantom-attack.sh` push them into the nodes.
2. In GNS3, start all nodes, wait for green.
3. In `gns3vm/`: `sh phantom-config.sh` then `sh phantom-roles.sh`.
4. Paste `fw1-vyos.conf` into VyOS-1 (telnet to console 5027) and `fw2-vyos.conf`
   into VyOS-2 (console 5032).
5. Reach check, both should answer:
   ```
   docker exec "$(docker ps --format '{{.Names}}' | grep -m1 GNS3.A1.)" ping -c2 10.1.0.10
   docker exec "$(docker ps --format '{{.Names}}' | grep -m1 GNS3.A2.)" ping -c2 10.1.0.10
   ```
   (The tail of `phantom-config.sh` runs these for you too.)

## Run the attack

One shot:
```
sh phantom-attack.sh
```
It pushes the scripts, starts the server at idle=10, then walks the steps:
R2 points 10.1.1.10 at A2, A2 transacts as A1, server idle-drops it, R2 drops the
/32, A1 rebuilds the same flow through FW1, A2 fires the RST with A1's seq. It
prints the server-side check at the end.

## Verify

- Server side, from the attack output or by hand on the VM shell:
  ```
  docker exec "$(docker ps --format '{{.Names}}' | grep -m1 GNS3.Server.)" ss -tan | grep 9000
  ```
  Nothing = the server closed the flow.
- FW1 side, on the VyOS-1 console:
  ```
  show conntrack table ipv4 | match 10.1.1.10
  ```
  ESTABLISHED = FW1 still believes the flow is open. That split is the desync.

## Prove FW2 is the weak link

Harden FW2 with the block at the bottom of `fw2-vyos.conf`, rerun
`phantom-attack.sh`. Strict uRPF on FW2 drops A2's src=10.1.1.10, the RST never
leaves, FW1 and the server stay in sync.

## After a restart

The addresses live in memory and vanish when nodes stop. After every restart:
`sh phantom-config.sh`, `sh phantom-roles.sh`, and re-paste the VyOS configs if
those nodes also restarted.

## Notes

- IPv4 only for now. The v6 hop-limit cousin is a follow-on.
- The route "broadcast" is a static /32 toggle on R2 standing in for a real
  advertisement, since phantom-node has no routing daemon. If you add FRR to the image later, A2 can originate it over OSPF instead and nothing else changes.


