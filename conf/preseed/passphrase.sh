#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# The passphrase of question 4 (03-installer IN-21, IN-22; STANDARD LG-02), run by
# questions.sh after question 5, in the custom entries too (IN-18): asked and checked as
# partman-crypto does (blockdev-keygen of partman-crypto 134), then left answered and seen, so
# partman-crypto takes it unasked; 30 on `Go Back`. Never echoed or logged (ST-06).
# Not `set -u`: the debconf shell library reads variables it may not have set.
set -e
# shellcheck source=/dev/null # the installer's debconf library, not on the build machine
. /usr/share/debconf/confmodule
db_get zethro/disk
db_subst partman-crypto/passphrase DEVICE "$RET"
db_subst partman-crypto/weak_passphrase MINIMUM 8
while :; do
	db_input critical partman-crypto/passphrase || true
	db_input critical partman-crypto/passphrase-again || true
	rc=0
	db_go || rc=$?
	[ "$rc" -ne 30 ] || exit 30
	db_get partman-crypto/passphrase
	pass=$RET
	db_get partman-crypto/passphrase-again
	template=
	if [ -z "$pass" ]; then
		template=partman-crypto/passphrase-empty
	elif [ "$pass" != "$RET" ]; then
		template=partman-crypto/passphrase-mismatch
	elif [ "$(printf %s "$pass" | wc -c)" -lt 8 ]; then
		db_fset partman-crypto/weak_passphrase seen false
		db_input critical partman-crypto/weak_passphrase || true
		db_go || true
		db_get partman-crypto/weak_passphrase
		[ "$RET" = true ] && break
	else
		break
	fi
	if [ -n "$template" ]; then
		db_fset "$template" seen false
		db_input critical "$template" || true
		db_go || true
	fi
	db_set partman-crypto/passphrase ""
	db_set partman-crypto/passphrase-again ""
	db_fset partman-crypto/passphrase seen false
	db_fset partman-crypto/passphrase-again seen false
done
db_fset partman-crypto/passphrase seen true
db_fset partman-crypto/passphrase-again seen true
db_fset partman-crypto/weak_passphrase seen true
