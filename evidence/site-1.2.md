# Evidence: the site pack 1.2

Prepared for the owner's approval. Nothing here is committed to the site. Each "Before" is the
live page at `https://zethro.pro/`, read on 2026-11-05. Line breaks inside a tag are added so
the file keeps its column limit, the browser treats them as spaces. Every "After" rests on the
rule cited under it.

## 1. Custom partitioning on the download page

Page `os.html`, section `Download`, a new paragraph after the paragraph that ends
`UEFI with Secure Boot and legacy BIOS are both supported.`, rule 03-installer IN-18.

Before: no sentence on the subject.

After:

```html
<p class="muted">Each image also has a custom partitioning entry. It opens the partitioner with
the disk as it is, proposes nothing, writes nothing and asks no passphrase until you act, and
it can install into your largest free space or let you build every partition by hand.</p>
```

## 2. Configuration page, the SSH file

Page `config.html`, rule 06-network SS-01 and SS-04.

Before:

```html
<p class="muted">Zethro's SSH settings live in <code>/etc/ssh/sshd_config.d/zethro.conf</code>,
with no root login, limited attempts and no forwarding. Put your own in another file in that
directory; Debian's <code>sshd_config</code> stays untouched. fail2ban watches the SSH log on
the server edition.</p>
```

After:

```html
<p class="muted">Zethro's SSH settings live in
<code>/etc/ssh/sshd_config.d/10-zethro.conf</code>, with no root login, limited attempts and no
forwarding. Put your own in <code>/etc/zethro/local/10-zethro.conf</code>, which that file reads
first. Debian's <code>sshd_config</code> stays untouched. fail2ban watches the SSH log on the
server edition.</p>
```

The home page shows the same path, `index.html`.

Before:

```html
<span class="c-d">$</span> <span class="c-t">zethro</span> why /etc/ssh/sshd_config.d/zethro.conf
```

After:

```html
<span class="c-d">$</span> <span class="c-t">zethro</span> why
/etc/ssh/sshd_config.d/10-zethro.conf
```

The line under it in that sample, the answer of `zethro why`, names 07-security and D05.1. The
real answer for this file is another chapter, so it needs a copy from a real run, see sec. 10.

## 3. Configuration page, the login shell

Page `config.html`, rule 05-shell-tools SH-01, STANDARD CF-04.

Before:

```html
<p class="muted">New users get the Zethro shell and prompt from <code>/etc/skel</code>; a user
who prefers bash runs <code>chsh -s /bin/bash</code>.</p>
```

After:

```html
<p class="muted">New users get zsh from the <code>DSHELL</code> line of
<code>/etc/adduser.conf</code> and the Zethro settings and prompt from <code>/etc/skel</code>. A
user who prefers bash runs <code>chsh -s /bin/bash</code>.</p>
```

## 4. Configuration page, the specification's path

Page `config.html`, rule 05-shell-tools DV-06.

Before:

```html
<p class="muted">The eleven chapters ship on the machine under
<code>/usr/share/doc/zethro</code>, and <code>man zethro-setup</code>,
```

After:

```html
<p class="muted">The eleven chapters ship on the machine under
<code>/usr/share/doc/zethro/spec</code>, and <code>man zethro-setup</code>,
```

The rest of the paragraph stays.

## 5. About page, the semicolon

Page `about.html`, section `The Team`. The new wording also drops the certificate from the
sentence, as the OS repository no longer asks for it and the Core repository still does, so
one sentence cannot state it for both.

Before:

```html
Contributions are welcome under the Developer Certificate of Origin; see CONTRIBUTING in each
repository.</p>
```

After:

```html
Contributions are welcome, and CONTRIBUTING in each repository gives the terms.</p>
```

## 6. A date on the comparison table

Page `core.html`, section `Compared`. The date is the page set's last recorded update, the
month is for the owner to confirm against the day the table was checked.

Before:

```html
<p class="muted" style="margin-top:14px">From each project's public documentation at the time of
writing. Corrections welcome through the repository.</p>
```

After:

```html
<p class="muted" style="margin-top:14px">From each project's public documentation as of October
2026. Corrections welcome through the repository.</p>
```

## 7. A Support page

New page `support.html`, from `SUPPORT.md`, with the head, header and footer of `about.html`,
the title `Zethro OS support` and the description `Where to get help with Zethro OS.`

Before: none, the address returns 404.

After, the content of `main`:

```html
<section style="border-top:0;padding-top:72px"><div class="wrap" style="max-width:760px">
  <h1 style="font-size:2rem">Support</h1>
  <p class="muted">We help with installing and running Zethro OS. Start with the guides, which
  an installed system also keeps under <code>/usr/share/doc/zethro/guides</code>. If they do not
  answer your question, open an issue with the form that fits your problem.</p>
  <div class="tbl" style="margin-top:20px"><table>
    <tr><th>Your problem</th><th>Where to write</th></tr>
    <tr><td>The installer stopped, or the system did not install or boot</td>
      <td><a href="https://github.com/zethro-os/zethro-os/issues/new/choose">The install
      form</a></td></tr>
    <tr><td>Something does not work on an installed system</td>
      <td><a href="https://github.com/zethro-os/zethro-os/issues/new/choose">The running system
      form</a></td></tr>
    <tr><td>A weakness in Zethro OS</td><td>security@zethro.pro</td></tr>
    <tr><td>A question that is not a problem</td><td>support_os@zethro.pro</td></tr>
  </table></div>
  <p class="muted" style="margin-top:18px">The forms ask for the release and the output of
  <code>zethro-doctor</code>. Read the output before you paste it, and leave out passwords, keys
  and tokens. We do not need your name or your address to help you.</p>
  <p class="muted">A weakness is never reported in an issue. Write to security@zethro.pro and
  give the project time to publish a fix.</p>
</div></section>
```

One link in the footer of `os.html`. `&middot;` stands for the page's middle dot.

Before:

```html
<div><a href="index.html">Home</a> &middot; <a href="core.html">Core</a> &middot; <a
href="legal.html">Terms</a></div>
```

After:

```html
<div><a href="index.html">Home</a> &middot; <a href="core.html">Core</a> &middot; <a
href="support.html">Support</a> &middot; <a href="legal.html">Terms</a></div>
```

## 8. The feed

New file `feed.xml`. The date is the launch date of the site's banner, for the owner to replace
if 1.0.2 is published on another day.

Before: none, the address returns 404.

After:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>Zethro OS releases</title>
    <link>https://zethro.pro/os.html</link>
    <description>New releases of Zethro OS</description>
    <language>en</language>
    <item>
      <title>Zethro OS 1.0.2</title>
      <link>https://zethro.pro/os.html#download</link>
      <guid isPermaLink="false">zethro-os-1.0.2</guid>
      <pubDate>Tue, 01 Dec 2026 08:00:00 GMT</pubDate>
      <description>Custom partitioning now opens the partitioner and leaves your disk alone
      until you act, each image has a shorter menu, the disk question names every disk, the
      computer starts Zethro first, zethro-update is the only updater, and zethro-verify checks
      a release without GnuPG. Upgrades from 1.0.1 are tested end to end.</description>
    </item>
  </channel>
</rss>
```

One line in the head of `os.html`, after the icon link.

Before: no such line.

After:

```html
<link rel="alternate" type="application/rss+xml" title="Zethro OS releases" href="feed.xml">
```

## 9. Sources

The configuration page's verdicts are in `evidence/website-config-1.0.1.md` on `dev/sweep-1.0`.
Its verdict on the specification's path predates D10.9, which put the chapters on the system
through `zethro-doc`, so the corrected path here is `/usr/share/doc/zethro/spec`.

## 10. Seen on the way, not in the list, no text proposed

| Page | The page says | The tree says |
|---|---|---|
| `os.html` | Lynis 82 out of the box | The full matrix of D10.20 measured 79 to 81 |
| `os.html` | The server carries unattended security updates | Removed in D10.16, UP-01 |
| `config.html` | Security updates from Debian install unattended | Removed in D10.16, UP-01 |
| `os.html` | `sqv`, `SHA256SUMS.sign`, `zethro-release.asc` | `gpgv`, `SHA256SUMS.sig`, `zethro-archive-keyring.pgp` |
| `os.html`, `config.html` | Eleven chapters | Nine files in `docs/spec` |
| `index.html` | The `zethro why` sample answers with 07-security | The SSH file is rule SS-01 of 06-network |

## 11. The pack, built

The pack is `/store/zethro/release/web-assets/zethro-www-v1.2.zip`, SHA-256
`9d5ed7ebc79d24ffa544656bd1411a8883d48469776eea1eb6371eb46a76cde1`, 20 files under `www/`.
Nothing is deployed; the deploy is the project owner's.

Applied: sections 1 to 8 and 10 as approved, with the owner's changes. The index sample's
answer line is copied from a matrix run: the cell `uefi-server-2g-encrypted-dhcp-fresh`, the
log at line 812, the command `zethro why /etc/ssh/sshd_config.d/10-zethro.conf` over SSH:

```
/etc/ssh/sshd_config.d/10-zethro.conf: written by zethro-setup 1.0.1, rule SS-01
```

The pages are the live site's ten pages, plus `anatomy.html`, which the live site serves
and the approval did not list. `404.html` is the live 404 page. Each page's head carries
`favicon.ico` and the Open Graph image `og-image.png`, from the web-assets directory.

Builder decisions, owner to confirm:

| # | Decision | Reason |
|---|---|---|
| 1 | The matrix has no check for `zethro why`. The run used a scratch clone of this branch with one check added to the runner and one line in the cell's expectation. Nothing of it is committed | A committed check is a test change and an increment of its own |
| 2 | The answer line keeps its colon, as verbatim output | Rule 3 covers prose; the sample's other lines are output too |
| 3 | The answer says 1.0.1, the version the tree carries | The tree has no 1.0.2 build number yet |
| 4 | Semicolons on the two touched lines of the Server and Hardened cards became commas | Rule 3 applies to every touched line |
| 5 | `sitemap.xml` gives `support.html` the date 2026-11-05 | No date was approved |
| 6 | `og:image` uses the absolute address of the image | Scrapers do not resolve a relative one |
| 7 | `style.css` and `mark.svg` come from the live site; the repository's generator builds different files | The pages need the live stylesheet |
| 8 | The base image is the pinned netinst 13.7.0 from the fetch cache; the DVD in `/store` fails its pin | Checksum mismatch on the DVD |
| 9 | The working-tree lint reads the ignored file `.claude/settings.local.json` and fails on it. The lint in a fresh clone of this branch passes | The file is the builder's local setting, not part of the tree |
| 10 | `www/` is not committed; the lint would reject the pages | The pages are not Zethro source files |

The diff of this increment is the evidence file alone.
