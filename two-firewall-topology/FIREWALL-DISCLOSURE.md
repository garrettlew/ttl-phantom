Author: Phoenix Long <pjlong@ucsc.edu>

# VyOS disclosure

This bundle does not include VyOS, and it cannot. VyOS is not ours to hand out, and
the two firewall nodes are not carried in the project. The .gns3 file only describes
the topology. It names the images each node uses, it does not contain them.

You will need to get VyOS and stand it up on your own GNS3 before this lab will run.
We are not distributing an installed VyOS disk. Each person sets up their own VyOS on
their own machine.

## What you have to provide yourself

- The VyOS image vyos-2026.02-generic-amd64.iso. Download it from vyos.io or use your
  own built copy, then add it to your GNS3 image library.
- The GNS3 base disk empty8G.qcow2. This ships with GNS3, it just has to be present in
  your image library.

## What is already in this bundle

- Node scripts: phantom-config.sh, phantom-roles.sh, phantom-attack.sh
- Phase scripts and server.py
- The one or two VyOS configs to paste depending on if you're doing 1 firewall topology or 2.
- The topology: the .gns3 file
- The Debian node image: phantom-node.tar (docker load this)

## How the two VyOS nodes differ

VyOS-1 is set to boot from its disk with no ISO attached. On a fresh setup that disk is
blank, so you install VyOS onto it yourself from the ISO, then paste fw1-vyos.conf.

VyOS-2 boots live from the ISO. You just paste fw2-vyos.conf into it.
