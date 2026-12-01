# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 07-security sec. 3 (R-SEC-03): a login shell says when a newer kernel than the running one
# is installed, so the administrator reboots; nothing reboots by itself.
if [[ -o login ]]; then
    typeset -a zethro_kernels=(/boot/vmlinuz-*(Nn:t))
    typeset zethro_newest=${${zethro_kernels[-1]}#vmlinuz-}
    if [[ -n $zethro_newest && $zethro_newest != $(uname -r) ]]; then
        print "zethro: kernel $zethro_newest is installed; reboot to use it."
    fi
    unset zethro_kernels zethro_newest
fi
