#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 George Vasilache <george@zethro.pro>
# 04-desktop LY-10 (STANDARD LG-02): LightDM's session-setup-script, run as root when the
# user has authenticated and before the session starts. Ends the greeter's own logind session
# once the user's is up, a background job so the login is never held: after 5 seconds the
# hand-over is over, and `loginctl terminate-user lightdm` frees the greeter user's manager
# and processes. No argument and nothing of the session is read (SC-01).
(
	sleep 5
	loginctl terminate-user lightdm
) >/dev/null 2>&1 &
exit 0
