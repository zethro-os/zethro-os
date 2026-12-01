# Install guide

Zethro OS installs in two stages (03-installer): Debian's installer with the Zethro answers,
then `zethro-setup` on the first boot. Boot the image; its menu has two entries, **Install
Zethro OS desktop** or **Install Zethro OS server** by the image, and the same install with
custom partitioning (below), and nothing else. Stage 1 needs no network.

## The six questions

| # | Question | Note |
|---|---|---|
| 1 | Language | Debian then asks the country, and the time zone where the country has several; the country sets the clock's zone, so choose the one you are in (English proposes the United States). `sudo timedatectl set-timezone Europe/Paris` changes it later |
| 2 | Keyboard | From the language by default |
| 3 | User | Full name, user name, password twice; the user administers the system with `sudo`, root stays locked |
| 4 | Encrypt the disk | Yes by default; the passphrase is asked after question 5 and at every boot |
| 5 | Drive | Each drive with its model, bus and size; the whole drive is used: GPT, `/boot`, LVM with `/` and 2 GiB of swap |
| 6 | SSH public key | Optional: paste one line, such as the content of `~/.ssh/id_ed25519.pub`; leave it empty to skip |

Question 5 lists every drive but the stick or disc you install from, such as
`nvme0n1: Samsung SSD 980 1TB, NVMe, 1000.2 GB`, and preselects the first, which is not
always the largest: check the model and the size before going on. The boot loader goes on
the drive chosen there, so no question follows. Nothing is written until the last question,
the SSH key, is answered (03-installer IN-15, IN-17, IN-21).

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

## Custom partitioning

The entry **Install Zethro OS desktop (custom partitioning)**, or the server's, installs
exactly as the plain entry, with one difference: in place of question 5 it opens the
installer's partitioner with the disk as it is, every existing partition listed. Nothing is
proposed, nothing is written and no passphrase is asked until you act there.

**Guided partitioning** offers two choices. The largest continuous free space makes an EFI
system partition of its own (or on BIOS the boot partition for GRUB), `/boot`, and the rest as
swap of 2 GiB and `/`; with question 4 yes the `/` and the swap are inside one encrypted
volume. Before it writes, a summary lists every partition it will create and the partitions
already on the drive, and says that no existing partition is changed; the passphrase follows.
It needs about 12 GB of free space and makes room for nothing. **Manual** returns to the
partitioner, where you make the partitions yourself, by the installer's own menus. If you
make an encrypted volume, the passphrase is asked at the encrypted volumes step, which is also
when the partition table is first written. An existing EFI system partition is not used: make a
new one. **Go Back** leaves the partitioner as in the plain installer. The install continues
from **Finish partitioning** (03-installer IN-18).

## Speech synthesis

The menu lists the two entries alone. To install with speech, select an entry and press
`e` (UEFI) or Tab (BIOS), add `speakup.synth=soft` to the line that starts with `linux` or to
the command line, and boot it with Ctrl+X or Enter; the installer then reads its screens
aloud (03-installer IN-19).

## Secure Boot is on but the installer does not start

A firmware with Secure Boot enabled but not active has no keys loaded, and refuses the boot
loader. In the firmware's key management choose **Restore Factory Keys** (the wording varies),
save and start again. Nothing on the disk changes.

## Printing

Printing is off on a new desktop. Debian's printing service, CUPS, has a weakness through which
a program of any user can overwrite a file as root, and Debian has no fix for it yet; with the
service off there is nothing to reach. To print, turn it on once:
`sudo systemctl enable --now cups`. It stays on through updates, and `sudo zethro-doctor`
checks that it runs inside its AppArmor profile (07-security HD-21).

## Help

Write to `support_os@zethro.pro` with the release (`cat /etc/zethro/release`), the edition and
what you saw. A weakness goes to `security@zethro.pro` instead (`SECURITY.md`).
