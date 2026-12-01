// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 George Vasilache <george@zethro.pro>
//! Unit tests of `sign.zig` (08-pipeline PB-04, RP-04, RL-11, RL-12): the key's pin, the
//! signing request and every refusal of `release-adopt` that needs no gpg.

const std = @import("std");
const sign = @import("sign.zig");
const verifier = @import("verify/main.zig");

const testing = std.testing;

const pin = "2E86F711F7565CB0060620968986AD054C013545";

/// `pair` repeated 32 times: a SHA-256 in hex.
fn hex(comptime pair: *const [2]u8) *const [64]u8 {
    const text = comptime blk: {
        var out: [64]u8 = undefined;
        for (0..32) |i| @memcpy(out[2 * i ..][0..2], pair);
        break :blk out;
    };
    return &text;
}
const other = "8DB7D9ED77FEF85764E895B673A5DA060FBBE9CA";

test "validFingerprint: 40 hexadecimal digits in capitals (RP-04)" {
    try testing.expect(sign.validFingerprint(pin));
    const bad = [_][]const u8{
        "",                                         pin[0..39],
        pin ++ "0",                                 "2e86f711f7565cb0060620968986ad054c013545",
        "2E86F711F7565CB0060620968986AD054C01354G", "2E86 F711F7565CB0060620968986AD054C0135",
    };
    for (bad) |b| try testing.expect(!sign.validFingerprint(b));
}

test "the committed conf/repo.zon pins the project owner's release key (RP-04)" {
    const committed = @embedFile("conf_repo");
    try testing.expectEqualStrings(pin, try sign.pinOf(committed));
    try testing.expectError(error.NoPin, sign.pinOf(".{ .url = \"https://x.example/\" }"));
    try testing.expectError(error.NoPin, sign.pinOf(".{ .key = \"2E86\" }"));
}

test "zethro-verify pins the key of conf/repo.zon (08-pipeline RP-10)" {
    try testing.expectEqualStrings(try sign.pinOf(@embedFile("conf_repo")), verifier.PINNED_FP_HEX);
}

const pub_one =
    \\pub:-:255:22:8986AD054C013545:1793361130:1887969130::-:::scSC:::::ed25519:::0:
    \\fpr:::::::::2E86F711F7565CB0060620968986AD054C013545:
    \\uid:-::::1793361130::HASH::Zethro Release <release@zethro.pro>::::::::::0:
    \\
;

test "publicFingerprint: the primary key of the one public key (PB-04)" {
    try testing.expectEqualStrings(pin, try sign.publicFingerprint(pub_one));
    const with_sub = pub_one ++
        \\sub:-:255:18:1111111111111111:1793361130::::::e:::::cv25519::
        \\fpr:::::::::1111111111111111111111111111111111111111:
        \\
    ;
    try testing.expectEqualStrings(pin, try sign.publicFingerprint(with_sub));
}

test "isPin: the one public key of a listing is the pin, or the key is refused (RL-08)" {
    try testing.expect(sign.isPin(pub_one, pin));
    try testing.expect(!sign.isPin(pub_one, "1111111111111111111111111111111111111111"));
    try testing.expect(!sign.isPin(pub_one ++ pub_one, pin));
    try testing.expect(!sign.isPin("", pin));
    const argv = sign.showKeys("/w/gnupg", "/w/k.pgp");
    try testing.expectEqualStrings("gpg", argv[0]);
    try testing.expectEqualStrings("/w/gnupg", argv[2]);
    try testing.expectEqualStrings("--show-keys", argv[6]);
    try testing.expectEqualStrings("/w/k.pgp", argv[7]);
}

test "publicFingerprint: refuses none, two keys and a secret key (PB-04)" {
    try testing.expectError(error.NoKey, sign.publicFingerprint(""));
    try testing.expectError(error.SeveralKeys, sign.publicFingerprint(pub_one ++ pub_one));
    const secret =
        \\sec:u:255:22:8986AD054C013545:1793361130:1887969130::u:::scSC:::+:::ed25519:::0:
        \\fpr:::::::::2E86F711F7565CB0060620968986AD054C013545:
        \\
    ;
    try testing.expectError(error.SecretKey, sign.publicFingerprint(secret));
    try testing.expectError(error.NoKey, sign.publicFingerprint("pub:-:255:22:X:1::::\n"));
}

test "handoverOk: an absolute, plain path (RL-11)" {
    try testing.expect(sign.handoverOk("/store/zethro/release"));
    try testing.expect(sign.handoverOk("/store/zethro/release/rehearsal"));
    const bad = [_][]const u8{ "", "release", "/store/../etc", "/store/a b", "/store/x\n" };
    for (bad) |b| try testing.expect(!sign.handoverOk(b));
}

test "request: REQUEST names the version, commit, key, digests and commands (RL-11)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    try sign.request(&w.writer, .{
        .version = "1.0.0",
        .commit = "653163a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6",
        .fingerprint = pin,
        .release_sha256 = @splat(0xab),
        .sums_sha256 = @splat(0x01),
        .dir = "/store/zethro/release/1.0.0",
    });
    const ab = hex("ab");
    const one = hex("01");
    const gpg = "gpg -u " ++ pin ++ " --digest-algo SHA512 ";
    try testing.expectEqualStrings(
        \\Zethro OS 1.0.0: signing request (08-pipeline RL-11)
        \\commit 653163a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6
        \\key 2E86F711F7565CB0060620968986AD054C013545
        \\
        \\
    ++ ab ++ "  request/Release\n" ++ one ++ "  request/SHA256SUMS\n" ++
        \\
        \\In /store/zethro/release/1.0.0, in your own session, after reading both files:
        \\
    ++ gpg ++ "--clearsign -o signed/InRelease request/Release\n" ++
        gpg ++ "--detach-sign -o signed/SHA256SUMS.sig request/SHA256SUMS\n" ++
        \\
        \\Then, as the build user, in the clone that staged the release:
        \\zig build release-adopt -Dsigned=/store/zethro/release/1.0.0/signed
        \\
    , w.written());
}

test "request: refuses a commit or key it cannot name (SC-01)" {
    var w: std.Io.Writer.Allocating = .init(testing.allocator);
    defer w.deinit();
    const ok: sign.Request = .{
        .version = "1.0.0",
        .commit = "653163a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6",
        .fingerprint = pin,
        .release_sha256 = @splat(0),
        .sums_sha256 = @splat(0),
        .dir = "/store/zethro/release/1.0.0",
    };
    var r = ok;
    r.commit = "653163a";
    try testing.expectError(error.BadValue, sign.request(&w.writer, r));
    r = ok;
    r.fingerprint = "2E86";
    try testing.expectError(error.BadValue, sign.request(&w.writer, r));
    r = ok;
    r.dir = "relative";
    try testing.expectError(error.BadValue, sign.request(&w.writer, r));
}

test "builtLine: where the signatures are awaited (RL-06)" {
    var buf: [160]u8 = undefined;
    try testing.expectEqualStrings(
        "release: 1.0.0 built, waiting for signatures in /store/zethro/release/1.0.0/signed\n",
        try sign.builtLine(&buf, "1.0.0", "/store/zethro/release/1.0.0/signed"),
    );
}

test "signedSet: exactly InRelease and SHA256SUMS.sig (RL-12)" {
    try sign.signedSet(&.{ "SHA256SUMS.sig", "InRelease" });
    try testing.expectError(error.MissingFile, sign.signedSet(&.{"InRelease"}));
    try testing.expectError(error.MissingFile, sign.signedSet(&.{}));
    try testing.expectError(
        error.ExtraFile,
        sign.signedSet(&.{ "InRelease", "SHA256SUMS.sig", "Release.gpg" }),
    );
    try testing.expectError(error.ExtraFile, sign.signedSet(&.{ "InRelease", "InRelease" }));
}

const clear =
    \\-----BEGIN PGP SIGNED MESSAGE-----
    \\Hash: SHA512
    \\
    \\Origin: Zethro OS
    \\-----BEGIN PGP SIGNATURE-----
    \\
    \\iHUEARYKAB0WIQSNt9ntd/74V2TolbZzpdoGD7vpygUCaQAAAAAKCRBzpdoGD7vp
    \\-----END PGP SIGNATURE-----
    \\
;

test "clearSigned: one message, SHA-512, nothing after its signature (RL-12)" {
    try sign.clearSigned(clear);
    const bad = [_][]const u8{
        "",
        "Origin: x\n" ++ clear,
        clear ++ "Origin: injected\n",
        clear ++ clear,
        clear ++ "\n",
        "-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA256\n" ++ clear[48..],
    };
    for (bad) |b| try testing.expectError(error.NotClearSigned, sign.clearSigned(b));
}

fn validsig(
    comptime fpr: []const u8,
    comptime algo: []const u8,
    comptime class: []const u8,
) []const u8 {
    return "[GNUPG:] VALIDSIG " ++ fpr ++ " 2026-10-30 1793362100 0 4 0 22 " ++ algo ++ " " ++
        class ++ " " ++ fpr ++ "\n";
}

const good =
    "[GNUPG:] NEWSIG\n[GNUPG:] KEY_CONSIDERED " ++ pin ++ " 0\n" ++
    "[GNUPG:] GOODSIG 8986AD054C013545 Zethro Release <release@zethro.pro>\n" ++
    validsig(pin, "10", "01");

test "status: one good signature by the pinned key, SHA-512 (RL-12)" {
    try sign.status(good, pin);
    try sign.status("[GNUPG:] PLAINTEXT 74 0 \n" ++ good, pin);
}

test "status: refuses every other verdict (RL-12)" {
    const goodsig = "[GNUPG:] GOODSIG 8986AD054C013545 Zethro Release\n";
    const wrong_key = goodsig ++ comptime validsig(other, "10", "00");
    try testing.expectError(error.WrongKey, sign.status(wrong_key, pin));
    const sha256 = goodsig ++ comptime validsig(pin, "8", "00");
    try testing.expectError(error.WrongDigest, sign.status(sha256, pin));
    try testing.expectError(error.NotOneSignature, sign.status(good ++ good, pin));
    const alone = comptime validsig(pin, "10", "00");
    try testing.expectError(error.NotOneSignature, sign.status(alone, pin));
    try testing.expectError(error.NotOneSignature, sign.status("", pin));
    const verdicts = [_][]const u8{
        "[GNUPG:] BADSIG 8986AD054C013545 Zethro Release\n",
        "[GNUPG:] ERRSIG 8986AD054C013545 22 10 00 1793362100 9 -\n",
        "[GNUPG:] EXPSIG 8986AD054C013545 Zethro Release\n",
        "[GNUPG:] EXPKEYSIG 8986AD054C013545 Zethro Release\n",
        "[GNUPG:] REVKEYSIG 8986AD054C013545 Zethro Release\n",
        "[GNUPG:] NO_PUBKEY 8986AD054C013545\n",
    };
    inline for (verdicts) |v|
        try testing.expectError(error.BadSignature, sign.status(good ++ v, pin));
}

test "armored: an ASCII-armored public key block, else binary (PB-04)" {
    try testing.expect(sign.armored("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\nmDMEaQ\n"));
    try testing.expect(!sign.armored("\x98\x33\x04"));
    try testing.expect(!sign.armored(""));
    try testing.expect(!sign.armored("-----BEGIN PGP PRIVATE KEY BLOCK-----\n"));
}
