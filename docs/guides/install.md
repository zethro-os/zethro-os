# Install guide

Zethro OS installs in two stages (03-installer): Debian's installer with the Zethro answers,
then `zethro-setup` on the first boot. Boot the image and choose **Install Zethro OS
desktop** or **Install Zethro OS server**; stage 1 needs no network.

## The six questions

| # | Question | Note |
|---|---|---|
| 1 | Language | Debian then asks the country, and the time zone where the country has several; the country sets the clock's zone, so choose the one you are in (English proposes the United States). `sudo timedatectl set-timezone Europe/Paris` changes it later |
| 2 | Keyboard | From the language by default |
| 3 | User | Full name, user name, password twice; the user administers the system with `sudo`, root stays locked |
| 4 | Encrypt the disk | Yes by default; the passphrase is asked after question 5 and at every boot |
| 5 | Disk | The whole disk is used: GPT, `/boot`, LVM with `/` and 2 GiB of swap |
| 6 | SSH public key | Optional: paste one line, such as the content of `~/.ssh/id_ed25519.pub`; leave it empty to skip |

Question 5 appears on a computer with more than one disk. It offers the disks in the
installer's order and preselects the first, which is not always the largest: check the size
shown before going on. The boot loader goes on the disk chosen there, so no question follows
(03-installer IN-08, IN-15).

Without a key, SSH accepts the password until the first key is in `~/.ssh/authorized_keys`;
from then on, keys only (06-network SS-02).

## A disk that held data

With encryption, the installer does not overwrite the disk with random data first, so the
install takes minutes rather than hours. On a disk that held data, the old blocks stay
readable outside the encrypted volume until they are written over. Wipe such a disk before
the install, from any live system:

```
$ sudo blkdiscard /dev/sdX        # a solid-state disk
$ sudo shred -n 1 -v /dev/sdX     # a rotating disk
```

`/dev/sdX` is the whole disk, not a partition; check the name with `lsblk` first, since
both commands destroy everything on it.

## The expert entry

**Install Zethro OS, expert (custom partitioning)** is where custom partitioning lives. It
installs the image's edition with the same answers, but leaves the disk to you: Debian's
partitioner offers its guided methods, with or without encryption, and `Manual`, where you
set every partition, file system and mount point yourself. It also asks every other question
the answers leave open, at Debian's lowest priority, and the security options: USBGuard,
auditd with a baseline rule set and, on the server, the strict profile, which turns SSH off
(R-SEC-10). Each option can also be added later; see the administrator guide.

## Help

Write to `support_os@zethro.pro` with the release (`cat /etc/zethro/release`), the edition and
what you saw. A weakness goes to `security@zethro.pro` instead (`SECURITY.md`).
