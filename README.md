# netbird-termux

Runs the [NetBird](https://netbird.io) client as root on a rooted Android phone, from Termux. It makes
a real network interface (`wt0`), so it doesn't take Android's VPN slot: another VPN app can run beside it.

Netbird's own install script doesn't know Android, and its Linux program expects things Android lacks.
This sets those up for it:

- **DNS:** Android has no `/etc/resolv.conf`. Netbird runs in its own mount namespace where `/system/etc`
  is a copy (links to the real files) plus a `resolv.conf`. The rest of Android doesn't see it.
- **The tun device:** Android calls it `/dev/tun`; `/dev/net/tun` is linked to it.
- **Settings and socket:** kept in `/data/adb/netbird` instead of `/etc`, `/var/lib` and `/var/run`.
- **Socket marks:** Android chooses the network (Wi-Fi, mobile) for each connection by its socket mark,
  and the marks Netbird sets for its own routing make Android refuse the connection ("network is
  unreachable"). Netbird is started with `NB_USE_LEGACY_ROUTING=true` and `NB_SKIP_SOCKET_MARK=true`.
- **Routing:** Android routes each app's traffic by its own rules and can skip an interface it didn't
  make, so a rule sends 100.64.0.0/10 (Netbird's addresses) to the main table, where `wt0`'s route is.

## Install

Root (Magisk, KernelSU or APatch) has to be allowed for Termux. In Termux:

```
curl -fsSL https://raw.githubusercontent.com/OpenJarvisProject/netbird-termux/main/install.sh | sh
```

It downloads the official Netbird release for your CPU from GitHub, checks it against Netbird's published
checksums, and installs the `nb` command. Run it again to update.

## Use

```
nb up                           # connect; the first time it prints a login link
nb up --setup-key <KEY>         # or log in with a setup key from the Netbird dashboard
nb up -m https://your.server    # self-hosted Netbird
nb status                       # connection and peers (nb status -d for details)
nb down                         # disconnect
nb stop                         # disconnect and stop the daemon
nb log                          # the daemon's log
nb help
```

Anything else goes straight to netbird (`nb version`, `nb debug ...`). `netbird` is installed as another
name for `nb`, so `netbird up`, `netbird status` and so on work as in Netbird's own docs.

- The connection lasts until the phone restarts. To connect at boot, install Termux:Boot and put `nb up`
  in a script in `~/.termux/boot/`.
- DNS servers netbird itself uses to reach its servers: 9.9.9.9 and 1.1.1.1. To change them, as root
  put `NB_DNS="192.168.1.1"` in `/data/adb/netbird/env`. Other Netbird environment variables can go there too.
- To remove it: `nb stop`, then `su -c "rm -rf /data/adb/netbird"` and `rm $PREFIX/bin/nb $PREFIX/bin/netbird`.

## Check that apps can reach your peers

From Termux as the normal user (not root): `nc -zv <a peer's 100.x address> <port>`. If that fails but
`su -c "nc -zv ..."` works, your Android routes app traffic differently; open an issue with the output of
`su -c "ip rule"`.

Netbird itself is © NetBird GmbH under its own licences; this repository only holds the scripts that set
it up. Scripts: MIT.
