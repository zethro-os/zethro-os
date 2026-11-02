## Verify before you install

Check the image against `SHA256SUMS`, and the sums against their signature with the
Zethro release key, `zethro-archive-keyring.pgp`, published beside them; the same key is in
the `zethro-keyring` package of an installed system. With GnuPG:

```
$ sha256sum --ignore-missing -c SHA256SUMS
$ gpgv --keyring ./zethro-archive-keyring.pgp SHA256SUMS.sig SHA256SUMS
```

Or with `zethro-verify`, which needs neither GnuPG nor `sha256sum` and accepts the key only
if it is the Zethro release key. It is published beside the images as
`zethro-verify-VERSION-amd64`, a static program for 64-bit Linux, and it is listed in
`SHA256SUMS`, so the same signature covers it. Check the sums with `gpgv` first, as above,
and then the program with `sha256sum`, so you trust it before you run it. Make it executable
and use it on the image. An installed system has it already in the `zethro-verify` package.

```
$ gpgv --keyring ./zethro-archive-keyring.pgp SHA256SUMS.sig SHA256SUMS
$ sha256sum --ignore-missing -c SHA256SUMS
$ chmod +x zethro-verify-VERSION-amd64
$ ./zethro-verify-VERSION-amd64 --key zethro-archive-keyring.pgp \
    --sums SHA256SUMS --sig SHA256SUMS.sig IMAGE.iso
```

`ok` on both lines and exit status 0 mean the image is the one Zethro signed; anything else,
`FAIL` and a status from 1 to 5, means do not use it.

Then write the image to a USB stick and follow the [install guide](install.md).
