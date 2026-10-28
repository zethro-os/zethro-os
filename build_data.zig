// SPDX-License-Identifier: BSD-2-Clause
//! Data of `build.zig`: the quick matrix cells (09-testing sec. 2) and the repository files
//! compiled into the tools as anonymous imports, the package lists and managed configuration
//! of zethro-setup (03-installer ST-08, ST-09) and the design sheet of the theme (04-desktop
//! TH-01). No targets, options or links (STYLE B19).

pub const files = [_][2][]const u8{
    // 03-installer IN-01: the recipe under test is the repository's own file.
    .{ "partman_recipe", "conf/preseed/partman.recipe" },
    .{ "list_server", "conf/packages/server.list" },
    .{ "list_server_only", "conf/packages/server-only.list" },
    .{ "list_desktop", "conf/packages/desktop.list" },
    .{ "list_uefi", "conf/packages/uefi.list" },
    .{ "list_bios", "conf/packages/bios.list" },
    .{ "conf_apt_recommends", "conf/apt/50-zethro-recommends.conf" },
    .{ "conf_netplan", "conf/netplan/zethro.yaml" },
    .{ "zethro_templates", "conf/preseed/zethro.templates" },
    .{ "theme_mark", "theme/mark/zethro-mark.svg" },
    .{ "conf_grub_dropin", "conf/grub/zethro.cfg" },
    .{ "conf_resolved", "conf/resolved.conf" },
    .{ "conf_sshd", "conf/ssh/10-zethro.conf" },
    .{ "conf_ssh_client", "conf/ssh/10-zethro-client.conf" },
    .{ "conf_upstream", "conf/upstream.zon" },
    .{ "conf_zsh_loader", "conf/shell/zethro.zsh" },
    .{ "conf_zsh_shell", "conf/shell/zethro-10-shell.zsh" },
    .{ "conf_zsh_aliases", "conf/shell/zethro-20-aliases.zsh" },
    .{ "conf_zsh_prompt", "conf/shell/zethro-30-prompt.zsh" },
    .{ "conf_zsh_login", "conf/shell/zethro-40-login.zsh" },
    .{ "conf_zsh_highlighting", "conf/shell/zethro-90-highlighting.zsh" },
    .{ "conf_zsh_skel", "conf/shell/skel-zshrc.zsh" },
    .{ "conf_starship", "conf/shell/starship.toml" },
    .{ "conf_lite_xl_colors", "conf/editors/lite-xl-colors.lua" },
    .{ "conf_lite_xl_plugin", "conf/editors/lite-xl-plugin.lua" },
    .{ "conf_lite_xl_desktop", "conf/editors/lite-xl.desktop" },
    .{ "conf_mimeapps", "conf/editors/mimeapps.ini" },
    .{ "conf_profile_server", "conf/shell/profile-server.sh" },
    .{ "conf_profile_desktop", "conf/shell/profile-desktop.sh" },
    .{ "conf_gitconfig", "conf/editors/gitconfig.ini" },
    .{ "conf_mc_skin", "conf/mc/default.ini" },
    .{ "conf_nanorc", "conf/editors/skel.nanorc" },
    .{ "conf_micro_settings", "conf/editors/micro-settings.json" },
    .{ "conf_micro_scheme", "conf/editors/zethro.micro" },
    .{ "conf_nftables", "conf/nftables.conf" },
    .{ "conf_nftables_dropin", "conf/systemd/nftables-zethro.conf" },
    .{ "conf_unattended", "conf/unattended-upgrades/52-zethro-unattended-upgrades.conf" },
    .{ "conf_needrestart", "conf/unattended-upgrades/50-zethro-needrestart.conf" },
    .{ "conf_xfce_panel", "conf/xfce/panel-default.xml" },
    .{ "conf_xfce_xfwm4", "conf/xfce/xfwm4.xml" },
    .{ "conf_xfce_shortcuts", "conf/xfce/xfce4-keyboard-shortcuts.xml" },
    .{ "conf_xfce_desktop", "conf/xfce/xfce4-desktop.xml" },
    .{ "conf_xfce_genmon", "conf/xfce/genmon-12.conf" },
    .{ "conf_sysctl_kernel", "conf/sysctl.d/50-zethro-kernel.conf" },
    .{ "conf_sysctl_net", "conf/sysctl.d/50-zethro-net.conf" },
    .{ "conf_modprobe_blacklist", "conf/modprobe.d/zethro-blacklist.conf" },
    .{ "conf_coredump", "conf/systemd/coredump-zethro.conf" },
    .{ "conf_limits_core", "conf/pam/limits-zethro-core.conf" },
    .{ "conf_tmp_mount", "conf/systemd/tmp-mount-zethro.conf" },
    .{ "conf_sudoers", "conf/sudoers.d/10-zethro.conf" },
    .{ "conf_pwquality", "conf/pam/pwquality-zethro.conf" },
    .{ "conf_debconf", "conf/debconf/zethro-selections.conf" },
    .{ "conf_fail2ban_jail", "conf/fail2ban/jail-zethro.conf" },
    .{ "conf_pam_faillock_preauth", "conf/pam/zethro-faillock-preauth.conf" },
    .{ "conf_pam_faillock", "conf/pam/zethro-faillock.conf" },
    .{ "conf_pam_umask", "conf/pam/zethro-umask.conf" },
    .{ "lynis_accepted", "tests/lynis-accepted.list" },
    .{ "conf_xfce_xsession", "conf/xsession/56zethro-xdg.sh" },
    .{ "conf_xsession_wallpaper", "conf/xsession/57zethro-wallpaper.sh" },
    .{ "conf_lightdm", "conf/lightdm/50-zethro.conf" },
    .{ "theme_design", "theme/design.zon" },
    .{ "theme_terminal", "theme/terminal.zon" },
};

pub const Edition = enum { server, desktop };

/// A cell of the quick matrix of 09-testing sec. 2; from D06.1 the server's is encrypted.
pub const Cell = struct {
    name: []const u8,
    edition: Edition,
    firmware: []const u8,
    cpus: []const u8,
    memory: []const u8,
    port: []const u8,
    timeout: []const u8,
    /// 03-installer IN-06: the cell types the passphrase of its image at boot.
    encrypted: bool = false,
    /// 09-testing MX-08: the static address of the image, where the cell's SSH goes.
    guest: ?[]const u8 = null,
};

/// 09-testing MX-07: cells running at once; each further cell waits for an earlier one.
pub const parallel_cells = 3;

/// 09-testing sec. 2 from D03.1: UEFI server, 2 GiB; BIOS desktop, 8 GiB, which installs and
/// settles longer; 4 CPUs each from D06.2 (MX-07); SSH on two loopback ports. The desktop's
/// is the static cell of MX-08.
pub const quick_cells = [_]Cell{
    .{
        .name = "uefi-server-encrypted-fresh",
        .edition = .server,
        .firmware = "uefi",
        .cpus = "4",
        .memory = "2048",
        .port = "10022",
        .timeout = "900",
        .encrypted = true,
    },
    .{
        .name = "bios-desktop-static-fresh",
        .edition = .desktop,
        .firmware = "bios",
        .cpus = "4",
        .memory = "8192",
        .port = "10023",
        .timeout = "1800",
        .guest = "10.0.2.20",
    },
    // 09-testing MX-10: the server test image, then zethro-update and its undo.
    .{
        .name = "uefi-server-encrypted-update",
        .edition = .server,
        .firmware = "uefi",
        .cpus = "4",
        .memory = "2048",
        .port = "10024",
        .timeout = "1500",
        .encrypted = true,
    },
};
