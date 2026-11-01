# Install guide

Zethro OS installs in two stages (03-installer): Debian's installer with the Zethro answers,
then `zethro-setup` on the first boot. Boot the image and choose **Install Zethro OS
desktop** or **Install Zethro OS server**; stage 1 needs no network. The menu has two more
entries, the same installs with custom partitioning (below), and nothing else.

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

**Install Zethro OS desktop (custom partitioning)** and **Install Zethro OS server (custom
partitioning)** install exactly as the plain entries, with one difference: question 5 is
replaced by the partitioner, opened once. It proposes, on the first drive, the EFI system
partition (or on BIOS the boot partition for GRUB) and `/boot`, and leaves `/` to you: with
question 4 no, the rest of the drive is free space; with yes, it is one partition for
encryption. Place `/` on the free space, or choose `Configure encrypted volumes`, give the
passphrase and place `/` on the encrypted volume; any drive may hold it. An encrypted `/`
needs `/boot` outside it, so the partitioner refuses to encrypt while no partition is
mounted on `/boot`, and says why (03-installer IN-18).

## Speech synthesis

The menu lists the four entries alone. To install with speech, select an entry and press
`e` (UEFI) or Tab (BIOS), add `speakup.synth=soft` to the line that starts with `linux` or to
the command line, and boot it with Ctrl+X or Enter; the installer then reads its screens
aloud (03-installer IN-19).

## Help

Write to `support_os@zethro.pro` with the release (`cat /etc/zethro/release`), the edition and
what you saw. A weakness goes to `security@zethro.pro` instead (`SECURITY.md`).
