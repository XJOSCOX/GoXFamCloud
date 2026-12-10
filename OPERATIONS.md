# GoXFamCloud V2 operations

## Health and capacity

| Signal | Warning | Critical | Where it appears |
| --- | --- | --- | --- |
| Windows D: | 80% used | 90% used | Windows Application log, source `GoXFamCloud-P7`, and a message to the signed-in owner |
| Ubuntu system and guarded data filesystems | 80% used | 90% used | Nextcloud bell for the owner and Ubuntu journal |
| Windows memory | Less than 15% RAM available or at least 85% committed | Less than 8% RAM available or at least 95% committed | Windows Application log and owner message |
| Ubuntu memory | Less than 2 GiB available | Less than 1 GiB available | Nextcloud bell and Ubuntu journal |
| Service and disk health | Private HTTPS check or health telemetry unavailable | VM, guarded mount, monitored guest service or container down, or a reported disk I/O error | Windows or Ubuntu according to which system detected the issue |

The native Windows task and Ubuntu timer check about every five minutes. On Ubuntu, incidents are available locally with `sudo journalctl -b -t goxfamcloud-health`. Guest notifications require a working Nextcloud instance. The Windows event log remains available if D: disappears. If the entire host loses power or connectivity, delivery requires the host to come back.

Docker restarts exited application containers under `unless-stopped`. The data UUID and mount checks gate the runtime and service startup. A running container that reports `unhealthy` generates a health alert. Docker restart policy covers process exits.

## Replacement host when D: survives

1. On a compatible Windows 11 Pro Hyper-V host, attach D: and preserve the drive letter and `D:\Drive\GoXFamCloud` directory layout. Keep the original VM off. Locate the existing `.vmcx` beneath `VM` and verify that system and data VHDXs exist under `Disks`. [Microsoft Hyper-V import options](https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/deploy/export-and-import-virtual-machines)
2. Review ownership and permissions on the deployment. Preserve SYSTEM, Administrators and the required VM identity. If the old owner SID does not resolve, grant the new owner the required access to the dedicated deployment paths. Keep the Windows SSH private key readable only by its intended owner and system administrators as required. Preserve its passphrase. Avoid resetting permissions on the drive.
3. In Hyper-V Manager, choose **Import Virtual Machine**, select the VM's configuration folder and choose **Register the virtual machine in-place**. Reconnect the existing virtual NIC to the replacement host's **Default Switch** when prompted. Verify the two disk paths and slots, fixed 16 GiB RAM and 8 vCPUs before starting. Verify the intended startup and shutdown actions and the **Shutdown** integration service. [Microsoft Hyper-V VM settings](https://learn.microsoft.com/en-us/powershell/module/hyper-v/set-vm)
4. Start the existing VM. Use VMConnect to read the guest IPv4 and current Default Switch gateway. Confirm the Ubuntu SSH host key fingerprint at the console against the pinned key in `Management\SSH`. Update the client alias address and, if the gateway changed, authorize only the replacement host's exact Default Switch source address in Ubuntu UFW. Verify a fresh pinned, key-only SSH login before retiring an obsolete SSH firewall rule.
5. Check the UUID guard and both private HTTPS endpoints, then verify Samba over Tailscale. Ubuntu's Tailscale identity, Serve settings, accounts, app state and SSH host keys travel on the VM disks. Install the official Tailscale Windows and Nextcloud Desktop clients as needed. A new Windows Tailscale device requires owner approval and an update to its exact access grant. Recreate the encrypted and signed Windows SMB mapping using its existing Samba account. Keep the original VM off while the imported instance uses its existing Tailscale identity.
6. Reapply the Windows health task by running `Management\Operations\Enable-GoxFamCloudHost.ps1` in Administrator Windows PowerShell. The reviewed scripts can be re-staged from [deploy/operations](deploy/operations/) if needed. Reconnect only the intended Nextcloud remote sync folder after checking for any local edits still queued on D:. Re-enter credentials locally and use the owner's separately held recovery methods if prompted.

The D: VM configuration and two disks contain the deployment, the app data and the guest services. Its restricted management folder holds the SSH client key, pinned host key and the Windows operations scripts. Windows VM registration, the Default Switch, client settings and the Windows health task are host-specific. Application installers come from official sources. The Git repository contains the deployment recipes and this procedure. Local sync files under `D:\Drive\GoXFamCloud-Sync` can include edits that have yet to reach the server.

This procedure covers loss of C: with D: intact. Independent recovery, verified restores and BitLocker remain P8 work.
