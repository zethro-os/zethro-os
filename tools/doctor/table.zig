// SPDX-License-Identifier: BSD-2-Clause
//! The coverage list of 09-testing sec. 5: every requirement marked T up to the current
//! release, and how it is verified: by a check of the doctor on the running system, by the
//! matrix, or by the build. Plain data, so the lint reads it without the checks.

pub const Kind = enum { runtime, matrix, build };

pub const Entry = struct { id: []const u8, kind: Kind, note: []const u8 };

pub const entries = [_]Entry{};
