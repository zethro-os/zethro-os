# Security policy

Zethro OS ships closed and opens deliberately (`docs/spec/07-security.md`). This page says
which releases receive fixes, how to report a weakness, and how to check what you download.

## Supported releases

| Release | Fixes |
|---|---|
| The current release | Yes: a Zethro release follows each Debian point release within one week (R-PIPE-06) |
| Older releases | No: `sudo zethro-update` moves a system to the current release |

Debian's packages receive Debian's security updates, which `sudo zethro-update` installs on
every release (R-SEC-03). A weakness in a Debian package is Debian's: report it to the Debian security team
as `https://www.debian.org/security/` describes.

## Reporting a weakness

Write to `security@zethro.pro` with the release (`/etc/zethro/release`), the edition, what
you saw and how to see it again. Please give the project time to publish a fix before you
publish the weakness. Reports in Zethro's own code, its configuration, its installer answers
and its pipeline are in scope; so is a setting of 07-security that does not hold.

## Checking a download

Each release publishes its images with `SHA256SUMS`, its signature `SHA256SUMS.sig` and the
release key `zethro-archive-keyring.pgp` (08-pipeline WS-02). Check the signature, then the
image:

```
$ gpg --no-default-keyring --keyring ./zethro-archive-keyring.pgp --verify SHA256SUMS.sig SHA256SUMS
$ sha256sum --check --ignore-missing SHA256SUMS
```

An installed system checks every package of the `zethro` repository against the same key
before it installs it (R-SEC-08).
