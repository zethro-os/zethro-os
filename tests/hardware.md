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

## Results

| Release | Date | Machine (model) | Firmware | Items ok | Items failed or not run |
|---|---|---|---|---|---|
| 0.8.0 | | | | | not run: to be run by the project owner |
