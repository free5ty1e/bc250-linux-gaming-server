# BC-250 Morning Checklist (Dec 8, 2026) — Pi's overnight feature work

## Done overnight (all committed on branch feature/initial-feature-set-and-backups)
- backup-repo-config.sh: 7z of gitignored site files, self-validating (TESTED 6/6)
- .llm-wiki/ knowledge base (schema + 7 pages + index + log) — committed
- 5 agent skills in .agents/skills/ + installed to ~/.agents/skills/
- Disk imaging + bare-metal restore with 1TB-upgrade expansion (docs/disaster-recovery.md)
- backup-glm-models.sh ready
- Public-repo hygiene: config.env extraction, sanitization, clean history (master pushed);
  feature branch work is local — push with: git push -u origin feature/initial-feature-set-and-backups

## Blocked overnight — needs you (all 5-minute items)
1. **NAS write access** (unblocks BOTH model archival and repo-config backup):
   sudo mount -o remount,uid=$(id -u),gid=$(id -g) /mnt/primedatapool
   (persist: edit uid/gid in /etc/fstab, then mount -a)
2. **GLM model archival** (after #1; ~1.1 TB download, resumable, runs in background):
   ./backup-glm-models.sh
3. **Repo-config backup** (after #1): ./backup-repo-config.sh
4. **Stop the Minecraft servers** (power; needs sudo):
   sudo systemctl disable --now bedrock-survival bedrock-creative
   (Radmin is ALREADY stopped/disabled + linger off — Pi did that)
5. **Kernel 7.3.8 cleanup** (from yesterday's incident — guide section 14):
   sudo grubby --remove-kernel=/boot/vmlinuz-7.3.8-300.fc45.x86_64
   sudo rm -rf /lib/modules/7.3.8-300.fc45.x86_64
   sudo rm -f /boot/vmlinuz-7.3.8-300.fc45.x86_64 /boot/initramfs-7.3.8-300.fc45.x86_64.img
6. **Disk image** (after #1; ~1-2 h for ~210 GB to NAS):
   sudo ./backup-disk-image.sh --test   # validate pipeline first
   sudo ./backup-disk-image.sh          # then the real image
   (restore to the 1 TB SSD later: boot live ISO, docs/disaster-recovery.md has the steps)

## Status right now
- radmin-vpn: STOPPED + disabled + linger off (power)
- bedrock servers: still running (need sudo to stop — item 4)
- Everything else: healthy
