## Verify before you install

Check the image against `SHA256SUMS`, and the sums against their signature with the
Zethro release key, `zethro-archive-keyring.pgp`, published beside them; the same key is in
the `zethro-keyring` package of an installed system:

```
$ sha256sum --ignore-missing -c SHA256SUMS
$ gpgv --keyring ./zethro-archive-keyring.pgp SHA256SUMS.sig SHA256SUMS
```

Then write the image to a USB stick and follow the [install guide](install.md).
