# GoXFamCloud V2 master plan

This is the implementation reference. Work on one phase at a time in the order below. Use official deployments and native tooling. Validate the changed functionality, record concise evidence in [PROGRESS.md](PROGRESS.md), and commit and push each completed phase. Wait for owner approval before starting the next phase. Reopen completed work only when needed to correct a dependency or defect. Obtain approval before changing the scope or architecture.

## Approved architecture

### Host and storage

| Component | Approved configuration |
| --- | --- |
| Host | CROSSHEROX, Windows 11 Pro |
| VM | Hyper-V Generation 2, Ubuntu Server 24.04 LTS, 16 GiB fixed RAM and 8 vCPUs |
| System disk | 64 GiB dynamic VHDX on D: |
| Data disk | Separate VHDX on D:, sized in P1 to deliver at least **800 GB (800,000,000,000 bytes) of usable application filesystem capacity** after filesystem overhead and any reservation. The system disk is separate. |
| Deployment root | `D:\Drive\GoXFamCloud`. VM configuration, both disks and dedicated deployment files reside below this root. |

Proposed contents of the approved directories:

| Directory | Contents |
| --- | --- |
| `VM` | Hyper-V VM configuration and VM-specific state |
| `Disks` | Separate system and data VHDXs |
| `Management` | Host-side management material, including protected local credentials where needed |
| `Documentation` | Deployment-specific runbooks and sanitized evidence |

P1 calculates the data VHDX allocation and verifies physical D: headroom for growth of both VHDXs. P2 measures usable bytes on the freshly mounted filesystem. The 800 GB target applies to the shared usable application filesystem. Immich, Nextcloud and Samba use separate persistent directories on that filesystem. Immich and Nextcloud use separate compatible databases and credentials. Samba keeps its own account state and serves only dedicated share paths. Changes to Immich and Nextcloud files go through the respective application.

All essential VM state must travel with D: or be independently recoverable so the deployment can move to another compatible Hyper-V host if D: survives. The replacement host provides Windows, Hyper-V and its Default Switch. P7 documents registration or import, reapplying required Windows permissions, verifying both disks, and restoring private access. [Microsoft Hyper-V import and export](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/deploy/export-and-import-virtual-machines)

### Applications, networking and security

- Use official Docker Engine and Docker Compose on Ubuntu. Choose supported stable Immich, Nextcloud and Samba releases and compatible database versions during their implementation phases. Record exact deployed versions and image pins. [Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
- Attach the VM to the Hyper-V Default Switch. Install Tailscale directly in Ubuntu and reuse the existing account. Restrict access to approved identities or devices. Use Tailscale Serve for private HTTPS and a supported private path for SMB. Public application ports and router port forwarding stay disabled. [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
- Use Ubuntu's firewall, SSH keys, disabled root and password SSH login, and automatic security updates. Restrict Windows deployment permissions while retaining the owner, SYSTEM, Administrators and required Hyper-V access.
- Require native SMB3 encryption on Windows. Verify signed SMB on the actual Samsung My Files client through Tailscale. Use individual accounts, least-privilege access and supported MFA. Keep credentials, identities and personal data out of Git.

### Operations and automation

- Use Immich for automatic Android photo and video uploads, Nextcloud for automatic uploads of supported Android files, and the official Nextcloud Desktop client for Windows synchronization. Preserve source originals and select the intended folders before enabling automation.
- Use Hyper-V automatic start without Windows login and graceful shutdown. Use Docker and systemd for service recovery. Verify the data filesystem's identity before dependent services start, and prevent writes into the backing directory if the mount is missing, wrong or read-only.
- Monitor essential service health, memory, disk health and storage. Notify at **80% storage usage** and raise a critical notification at **90%**. Track free space on host D: as well as usage of the shared guest filesystem because the two limits are independent.

## Implementation sequence and completion

| Phase | Scope and dependency | Implementation steps | Completion criteria |
| --- | --- | --- | --- |
| **P0 — Planning and architecture** | Approved V2 design and GitHub repository | Record architecture, phase gates, progress and Git exclusions. | Four foundation files validated, committed and pushed. Owner review gates P1. |
| **P1 — Host and storage** | Approved P0 | Verify host resources and D: headroom. Set up the approved layout, restricted Windows ACLs and Generation 2 VM with both VHDXs on D:. Determine the data VHDX size for the usable target. | Verify resources, disk and configuration paths, required ACLs and allocation headroom. Record the sizing calculation and verify actual usable bytes on the mounted filesystem in P2. |
| **P2 — Ubuntu and security** | Approved P1 | Install Ubuntu on the system VHDX. Configure and identify the data filesystem, persistent mount, firewall, key-only SSH and automatic security updates. | Verify boot, data capacity and mount identity, approved SSH access, rejected password/root login and active update scheduling. |
| **P3 — Docker infrastructure** | Approved P2 | Install Docker Engine and Compose from the official source. Configure guarded persistent runtime storage, service startup and private networking. | Verify the official packages and Compose, and confirm runtime storage stays on the correct filesystem. A missing or mismatched mount must refuse startup or writes to fallback storage. |
| **P4 — Cloud applications** | Approved P3 | Deploy stable Immich, Nextcloud and Samba. Set separate persistent paths and databases. Use synthetic files for initial checks. | Apps work and keep test data across a service restart. Database ports remain private and Samba shares are separate from app-managed storage. |
| **P5 — Private networking and file access** | Approved P4 | Enroll Ubuntu in the existing Tailscale account, configure private HTTPS and SMB, restrict access to approved clients, and check listeners and routing. | Verify HTTPS certificate and access from an approved client, denial for an unapproved path, encrypted Windows SMB3 and signed Samsung SMB through Tailscale. Verify public ports and router forwarding remain closed. |
| **P6 — Accounts and automatic synchronization** | Approved P5 | Configure individual accounts and share permissions, enable MFA where supported with owner recovery, and configure the native Android and Windows clients. | Verify a permitted and denied access case, a fresh MFA login where supported, automatic uploads of representative media and supported files, and Windows sync. Preserve originals. |
| **P7 — Operational readiness and portability** | Approved P6 | Configure unattended VM start, graceful shutdown, guarded recovery and health notifications. Document moving the D: deployment to a compatible host and recovering host-specific configuration. | Verify service recovery, startup before Windows login and targeted notification delivery. Show that all essential deployment files reside on D: or can be recovered separately. Document the replacement-host procedure and 80%/90% storage thresholds. |
| **P8 — Independent backups and disk encryption** | Approved P7 and external SSD available | Configure Restic with independent encrypted recovery copies, verify a representative restore and confirm off-host recovery-key custody. With approval, enable BitLocker on C: and D: and configure D: auto-unlock. | Verify independent recovery and off-host key access, then confirm both volumes are protected and D: unlocks so the VM and services start before Windows login. |
| **P9 — Future expansion and final migration** | Approved P8 and owner-approved migration scope | Plan NAS integration and additional independent protection. Migrate Google data in controlled batches and compare records and representative originals. | Verify independent recovery, migration integrity and final production acceptance. Keep Google One and originals until independent recovery is established. Cancel Google One only after final acceptance and owner approval. |

Restic installation, temporary backup repositories, BitLocker enablement and NAS preparation are outside P0–P7. The external SSD gates P8. NAS integration belongs to P9.
