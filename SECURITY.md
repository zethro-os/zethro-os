# Security policy

Zethro OS ships closed and opens deliberately, as `docs/spec/07-security.md` describes. This
page says which releases we fix, how to report a weakness and how to check a download.

## Supported releases

| Release | Fixes |
|---|---|
| The current release | Yes, we follow each Debian point release within one week |
| Older releases | No, `sudo zethro-update` moves a system to the current release |

Debian's packages receive Debian's security updates, and `sudo zethro-update` installs them on
every release. A weakness in a Debian package belongs to Debian. Report it to the Debian
security team as `https://www.debian.org/security/` describes.

## Reporting a weakness

Write to `security@zethro.pro`. Give the release from `/etc/zethro/release`, the edition, what
you saw and how to see it again. Please give us time to publish a fix before you publish the
weakness. We take reports in Zethro's own code, its configuration, its installer answers and
its build pipeline. A setting from `docs/spec/07-security.md` that does not hold is in scope
too.

Do not describe a weakness in a public issue. The security form of the issue tracker only
points here.

## Checking a download

Each release publishes its images with `SHA256SUMS`, the signature `SHA256SUMS.sig` and the
release key `zethro-archive-keyring.pgp`. Check the signature first, then the image:

```
$ gpg --no-default-keyring --keyring ./zethro-archive-keyring.pgp --verify SHA256SUMS.sig SHA256SUMS
$ sha256sum --check --ignore-missing SHA256SUMS
```

An installed system checks every package of the `zethro` repository against the same key
before it installs the package.
