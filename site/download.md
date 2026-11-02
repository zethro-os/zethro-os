## Verify before you install

Check the image against `SHA256SUMS`, and the sums against their signature with the
Zethro release key, `zethro-archive-keyring.pgp`, published beside them; the same key is in
the `zethro-keyring` package of an installed system. With GnuPG:

```
$ sha256sum --ignore-missing -c SHA256SUMS
$ gpgv --keyring ./zethro-archive-keyring.pgp SHA256SUMS.sig SHA256SUMS
```

Or with `zethro-verify`, which needs neither GnuPG nor `sha256sum` and accepts the key only
if it is the Zethro release key. It is in the `zethro-verify` package of an installed
system; before that, build it with Zig 0.17 from `tools/verify/main.zig` in the source:

```
$ zethro-verify --key zethro-archive-keyring.pgp --sums SHA256SUMS --sig SHA256SUMS.sig IMAGE.iso
```

`ok` on both lines and exit status 0 mean the image is the one Zethro signed; anything else,
`FAIL` and a status from 1 to 5, means do not use it.

Then write the image to a USB stick and follow the [install guide](install.md).
