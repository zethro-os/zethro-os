# Hardware checklist

The checklist of 09-testing sec. 4, run per release by the project owner (decision of the
project owner, D08.1) on the three machines of the Test machines row in `docs/PROCESS.md`,
of different vendors, one a laptop with Wi-Fi, from a USB stick of the release's image, and
on the reference box and in VirtualBox. Each item is `ok`, `fail` with what was seen, or
`not run` with the reason (docs/PROCESS.md rule 11); a result names the release, the date
and the machine's model.

## Items

| # | Item | Requirement |
|---|---|---|
| H-01 | The image boots on UEFI with Secure Boot on, its menu with the Zethro theme | R-BASE-05, R-SEC-07, R-DESK-06 |
| H-02 | The install with encryption completes; the six questions only | R-INST-01, R-INST-05 |
| H-03 | The first boot completes: the passphrase, stage 2, the login | R-INST-02 |
| H-04 | Wi-Fi connects from the settings (the laptop) | R-DESK-04 |
| H-05 | Sound plays (desktop edition) | R-DESK-04 |
| H-06 | Bluetooth finds a device | R-DESK-04 |
| H-07 | Display scaling from the settings | R-DESK-04 |
| H-08 | Suspend and resume | 09-testing sec. 4 |
| H-09 | Printing to a network printer | R-DESK-04 |
| H-10 | `sudo zethro-doctor` passes and reports `SecureBoot enabled` | R-SEC-07 |
| H-11 | `sudo zethro-update` from the previous release, then the doctor | R-PIPE-05 |
| H-12 | The reference box boots to login in under 20 seconds, no service waiting for the network | R-BASE-04 |
| H-13 | The image installs and boots in VirtualBox, UEFI and BIOS | R-BASE-05 |
| H-14 | On a machine with another operating system on its first internal disk: after the install `efibootmgr` lists `Zethro OS` first, with no ghost entry, and again after two reboots; when the install drive is not the first, the installer's last screen names the firmware's boot order | R-INST-02, 03 ST-18, IN-23 |
| H-15 | The first boot: the greeter does not appear before stage 2 ends, one plain line on the screen meanwhile; the first login has Zethro's panels and shortcuts; a user added with `adduser` after it has them too | 04 LY-08, LY-09 |
| H-16 | No kernel or firewall line on the console during the first boot, a boot, or a firewall drop; `journalctl -k` holds the drops, at most 5 a minute | 07 HD-17 |
| H-17 | After login `loginctl list-sessions` shows no session of the user `lightdm` within 10 seconds, and `free -m` is about 86 MiB lower than with it | 04 LY-10 |
| H-18 | Bluetooth finds a device from the settings with the applet not started: `blueman-manager` opens, `pgrep blueman-applet` finds nothing at login | R-DESK-04, 04 LY-07 |
| H-19 | The desktop's idle memory 60 seconds after login, measured with the doctor, on each machine: the figure is written in the results; the doctor's line `within 1300 MiB (hardware)` | R-BASE-03 |
| H-20 | `time sudo zethro-doctor` under 3 seconds; `sudo zethro-doctor --full` builds the examples | 09 sec. 5 |
| H-21 | As a user, `swapon --show` and `ip -br a` run by name | 05 ED-04 |
| H-22 | The top bar has no `XXX` item; the menu button shows the icon `zethro-menu`, without text, and, on hover, an accent ring (the button's widget name `whiskermenu-button` is to be confirmed) | 04 LY-11 |
| H-23 | `Go Back` at questions 4, 5, the passphrase and 6 returns to the question before; at question 4 it asks it again; `Go Back` in Debian's own questions and the menu it leads to are written down | 03 IN-22 |
| H-24 | The kernel's warnings at boot are listed as expected when they name the firmware (ACPI, DMI, BIOS tables) or the Wi-Fi driver and its firmware, and none names a Zethro file or service | D10.12 item 11 |
| H-25 | The custom partitioning entries: the encryption answer no (the rest of the drive free), yes with `Configure encrypted volumes` and `/` placed by hand, and the refusal with `/boot` deleted, before the passphrase; each drive's model, bus and size on the disk question, the stick left out; speech by `speakup.synth=soft`; the main menu's title | 03 IN-17, IN-18, IN-19 |
| H-26 | Swap, as installed: `swapon --show` lists one volume of 2 GiB inside the encrypted volume (a fixed size in every install; sizing by the memory is a later row, no change in D10.16); the person writes down the size the machine would want | 03 IN-01, D10.16 |
| H-27 | After a boot with Bluetooth in use or not: `systemctl is-enabled blueman-mechanism.service` says `disabled`; the Bluetooth settings still start the mechanism on demand and pair a device; `zethro-doctor` is clean | 04 LY-07, 07 HD-18 |
| H-28 | The first boot after the install, from the firmware's boot menu to stage 2's last line, shows no unit lines, no kernel text and no splash-less console; stage 2 prints only its own lines | 07 HD-17, 03 IN-24 |
| H-29 | `systemctl list-timers` shows neither `apt-daily.timer` nor `apt-daily-upgrade.timer`; `dpkg -l unattended-upgrades` finds nothing; `zethro-update` is the one updater and `zethro-doctor` says so | 07 UP-01 |
| H-30 | The country step on English shows United States, Romania, Switzerland, then the countries of Europe by name, then `other` | 03 IN-25, D10.17 |
| H-31 | On a drive that holds a recovery partition, an EFI system partition, an NTFS system partition, 29 GB free and a second recovery partition, `Install Zethro OS desktop (custom partitioning)` with the encryption answer yes, after `Guided partitioning`, shows the summary, then asks the passphrase: only new partitions, an EFI system partition of its own among them, in the free space, and that no existing partition is changed; after the install `swapon --show` lists 2 GiB of swap and Windows still starts from the firmware's boot menu; the partitioner opens first and the guided choice is the owner's (H-38) | 03 IN-18, D10.17, D10.20 |
| H-34 | The desktop image shows `Install Zethro OS desktop`, and its custom partitioning entry, nothing of the server and no rescue entry; the server image the server's | 03 sec. 1, D10.17 |
| H-38 | `Install Zethro OS desktop (custom partitioning)` runs the questions, then shows the partitioner with the disk as it is, every existing partition listed: nothing proposed, nothing written, no passphrase asked. `Guided partitioning` offers the largest free space and `Manual`, no whole disk. A guided install with encryption, and one by hand, leave every existing partition as it was; a passphrase is asked at the encrypted volumes step | 03 IN-18, D10.20 |
| H-40 | In the same entry `Manual`, then `Finish partitioning` with no root file system, shows the error once and returns to the menu; `Go Back` leaves to the main menu; `Partition disks` returns | 03 IN-18, D10.20 |
| H-35 | The first boot of the installer detects the network card; one boot on H2 did not and offered the long list of drivers, and a restart detected it. Open, seen once | 03 sec. 2, D10.18 |

## Results

| Release | Date | Machine (model) | Firmware | Items ok | Items failed or not run |
|---|---|---|---|---|---|
| 0.8.0 | | | | | not run: to be run by the project owner |
