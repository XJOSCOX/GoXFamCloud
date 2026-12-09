# GoXFamCloud V2 progress

Use [MASTER_PLAN.md](MASTER_PLAN.md) for the approved design, scope and completion criteria.

| Phase | Status | Evidence or gate |
| --- | --- | --- |
| P0 — Planning and architecture | **Completed** | Owner reviewed and accepted `f36da49`. |
| P1 — Host and storage | **Completed** | Owner reviewed and accepted `d6cab4e`. Host resources, restricted D: layout, both dynamic VHDXs and the powered-off Hyper-V VM were verified. |
| P2 — Ubuntu and security | **Completed** | Owner reviewed and accepted `8145795`. Verified the persistent guarded data mount, key-only SSH, scoped UFW and automatic security updates after a guest reboot. |
| P3 — Docker infrastructure | **Completed** | Verified guarded Docker and containerd storage, the root-only Docker socket, unchanged firewall and TCP listeners, and native Compose restart behavior. |
| P4 — Cloud applications | Awaiting approval | Owner review of P3 is required before deploying applications. |
| P5–P7 | Pending | Each phase starts only after the preceding phase is completed and approved. |
| P8 — Independent backups and disk encryption | Deferred | External SSD and separate approval required. |
| P9 — Future expansion and final migration | Pending | Requires P8 recovery evidence and owner-approved migration scope. |

## P1 evidence — December 9, 2026

- **Host admission.** CROSSHEROX reported Windows 11 Pro, an active hypervisor, 32 logical processors and 66,222,604,288 bytes of physical memory. Six samples found at least 44,951 MiB available, a 7% peak CPU load and 33.92% projected commit after adding 16 GiB.
- **Full disk growth.** Healthy NTFS D: had 1,223,149,993,984 free bytes before provisioning. Both disks can grow to a combined 948,719,476,736 logical bytes. The budget leaves 240,070,778,880 bytes after reserving another 32 GiB for VM state and VHDX overhead.
- **Data sizing.** The 880,000,000,000-byte VHDX leaves a projected 809,600,000,000 usable bytes after an 8% allowance for partitioning, filesystem overhead and reserved space. Actual usable capacity is a P2 measurement.
- **Paths and permissions.** The existing empty deployment root received the approved `VM`, `Disks`, `Management` and `Documentation` directories. Read-back verified no broad grants on the 13 scoped objects. The root owner was preserved, and the owner, SYSTEM, Administrators and VM identity retained their required access.
- **Hyper-V.** `GoXFamCloud` is a powered-off Generation 2 VM with 16 GiB fixed RAM, eight vCPUs, the existing Default Switch, and Secure Boot using the Microsoft UEFI CA template. Configuration, checkpoint and smart paging paths are under `D:\Drive\GoXFamCloud\VM\GoXFamCloud`. The dynamic 64 GiB system VHDX is at SCSI 0:0 and the dynamic 880 GB data VHDX is at SCSI 0:2, both under `D:\Drive\GoXFamCloud\Disks`.

## P2 evidence — December 9, 2026

- Canonical's signature on the checksum manifest was verified against its published CD image signing-key fingerprint. The official Ubuntu Server 24.04.5 LTS amd64 image matched SHA-256 `97f3d7ffb032c3eb3b23d2c8be9cc76e60c2c1f2c0146ba5ba9fe01cafae0fd8`. The verified ISO is stored in the protected D: management tree outside Git. [Ubuntu releases](https://releases.ubuntu.com/24.04/) · [Canonical verification procedure](https://documentation.ubuntu.com/security/software-integrity/image-verification/)
- The VM booted the installer with only the 64 GiB system VHDX attached. The owner generated a dedicated Ed25519 key under the protected D: management directory. Windows verified that the private key has no allow entries outside its owner, SYSTEM and Administrators.
- The owner logged in to the installed Ubuntu guest. Hyper-V verified that installer media was ejected and the unchanged, blank 880 GB data VHDX was returned to SCSI 0:2. The guest's console Ed25519 host-key fingerprint matched the Windows SSH handshake. The host key and private-network alias were pinned in the dedicated D: SSH config.
- The key-only Windows SSH session located the blank data disk by its SCSI identity and exact byte size. The ext4 filesystem made **821,020,155,904 bytes available** at `/srv/goxfamcloud/data`, exceeding the 800,000,000,000-byte target with the default ext4 reservation. The guest uses a UUID entry in `/etc/fstab`. The unmounted directory is root-owned, mode `0000` and immutable. The root fallback-write probe failed as expected before mounting.
- OpenSSH password, keyboard-interactive and remote root login were disabled after the key-only login succeeded. A separate Windows probe confirmed the pinned host identity, that the server offers only public-key authentication, and that root access is rejected. UFW started with deny incoming, allow outgoing, and a single TCP 22 rule scoped to the Windows Default Switch source and guest interface.
- After the guest reboot, DHCP assigned a new address. The existing host key matched before the Windows `goxfamcloud` SSH alias was updated. A fresh key-only login verified the live ext4 UUID against `/etc/fstab`, the same **821,020,155,904 usable bytes**, and the unchanged UFW policy.
- Ubuntu's security update log recorded a successful upgrade run, followed by a run with no eligible unattended upgrades. Both APT timers were active after reboot and the effective unattended-reboot setting was false.

## P3 evidence — December 9, 2026

- Docker Engine and CLI **29.10.1**, containerd **2.4.2** and Compose **5.8.1** were installed from Docker's signed Ubuntu `noble/stable` APT repository. The signing key is scoped to that source with `Signed-By`. [Docker's Ubuntu installation guide](https://docs.docker.com/engine/install/ubuntu/)
- Docker data persists at `/srv/goxfamcloud/data/docker` and containerd data at `/srv/goxfamcloud/data/containerd`. Docker uses the containerd image store. `containerd.service`, `docker.socket` and `docker.service` are ordered after and bound to the UUID-backed mount. Their shared pre-start guard requires the expected writable ext4 mount and confirms that both runtime directories belong to it. Private mount-namespace checks passed for missing, incorrect and read-only mounts, and the actual data mount stayed online. [Docker's containerd image store](https://docs.docker.com/engine/storage/containerd/)
- A network-isolated BusyBox container managed by Compose returned after a Docker service restart through `restart: unless-stopped`. The test used `busybox@sha256:a7dbc319b1438115a207e11930dc4bb3e643dcb3ec0bdd694bb36cd8fad289ec`. The synthetic container was removed after the test.
- Initial startup exposed a loopback listener from containerd's unused Kubernetes CRI streaming plugin. The plugin was disabled, and a fresh synthetic container ran successfully with the final configuration. `containerd.service`, `docker.socket` and `docker.service` finished active and enabled. `/run/docker.sock` is owned by `root:root` with mode `0600`. The final check found no runtime TCP listener, no default Docker bridge and no runtime data in `/var/lib/docker` or `/var/lib/containerd`. [containerd CRI configuration](https://github.com/containerd/containerd/blob/main/docs/cri/config.md)
- The live UFW policy, IPv4 and IPv6 firewall rules, forwarding flags and TCP listener inventory matched the pre-start baseline. Docker's default bridge, firewall rule management, IP forwarding and userland proxy are off. Application networking and port exposure require review before publication. [Docker packet filtering and firewalls](https://docs.docker.com/engine/network/packet-filtering-firewalls/)

**Next decision is owner approval to start P4.**
