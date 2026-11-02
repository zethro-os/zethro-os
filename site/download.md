## Verify before you install

Check the sums against their signature with the Zethro release key,
`zethro-archive-keyring.pgp`, published beside them, and the image against the sums, with
`zethro-verify`. It needs nothing else; the same key and command are in the `zethro-keyring`
package of an installed system. It accepts the key only if it is the Zethro release key:

```
$ zethro-verify --key zethro-archive-keyring.pgp --sums SHA256SUMS --sig SHA256SUMS.sig IMAGE.iso
```

`ok` on both lines and exit status 0 mean the image is the one Zethro signed; anything else,
`FAIL` and a status from 1 to 5, means do not use it. Without a Zethro system, build it with
Zig 0.17 from `tools/verify/main.zig` in the source.

Then write the image to a USB stick and follow the [install guide](install.md).
