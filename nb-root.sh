# Runs as root (called by `nb` through su). Keeps everything in /data/adb/netbird.
# Android's /bin/sh (mksh) runs this: plain POSIX sh only.

NB=${NB_DIR:-/data/adb/netbird}
ETC=${NB_ETC:-/system/etc}
TERMUX=${NB_TERMUX:-/data/data/com.termux/files/usr}
SH=${NB_SH:-/system/bin/sh}
SOCK="unix://$NB/nb.sock"
PIDFILE=$NB/daemon.pid
LOG=$NB/client.log
RULE_PREF=5000
VPN_NET=100.64.0.0/10

export HOME="$NB" NB_STATE_DIR="$NB/state"
# Android picks each connection's network (Wi-Fi, mobile) by the socket's mark. Netbird marks its own
# sockets for its Linux routing, which Android then can't route ("network is unreachable"): leave
# sockets unmarked and use Netbird's plain routing. (Can be changed in the env file.)
export NB_USE_LEGACY_ROUTING=true NB_SKIP_SOCKET_MARK=true
[ -f "$TERMUX/etc/tls/cert.pem" ] && export SSL_CERT_FILE="$TERMUX/etc/tls/cert.pem"
[ -f "$NB/env" ] && . "$NB/env"

die() { echo "nb: $*" >&2; exit 1; }

running() {
	[ -f "$PIDFILE" ] && pid=$(cat "$PIDFILE") && [ -n "$pid" ] && [ -d "/proc/$pid" ] && [ -S "$NB/nb.sock" ]
}

netbird() { "$NB/netbird" --daemon-addr "$SOCK" "$@"; }

# Inside a private mount namespace: give netbird an /etc with a resolv.conf (Android has none, and
# netbird is a plain Linux program that reads it). The rest of Android doesn't see this.
in_namespace() {
	mkdir -p "$NB/sysetc" "$NB/state"
	mount --bind "$ETC" "$NB/sysetc" || die "couldn't bind $ETC"
	mount -t tmpfs -o mode=755 tmpfs "$ETC" || die "couldn't mount over $ETC"
	for f in "$NB/sysetc"/* "$NB/sysetc"/.[!.]*; do
		[ -e "$f" ] || [ -L "$f" ] || continue
		ln -s "$f" "$ETC/${f##*/}"
	done
	rm -f "$ETC/resolv.conf"
	for ns in ${NB_DNS:-9.9.9.9 1.1.1.1}; do echo "nameserver $ns"; done > "$ETC/resolv.conf"
	exec "$NB/netbird" service run --daemon-addr "$SOCK" --log-file "$LOG"
}

start() {
	running && return 0
	[ -x "$NB/netbird" ] || die "netbird isn't installed in $NB (run the installer again)"
	# Android calls the tun device /dev/tun; Linux programs look for /dev/net/tun.
	if [ ! -e /dev/net/tun ] && [ -e /dev/tun ]; then mkdir -p /dev/net && ln -s /dev/tun /dev/net/tun; fi
	rm -f "$NB/nb.sock"
	if [ -x "$TERMUX/bin/unshare" ]; then
		# util-linux's unshare makes the new namespace's mounts private by default.
		set -- "$TERMUX/bin/unshare" -m --propagation private
	else
		die "unshare not found: run 'pkg install util-linux' in Termux"
	fi
	setsid "$@" "$SH" "$NB/nb-root.sh" _namespace </dev/null >>"$NB/daemon.out" 2>&1 &
	echo $! > "$PIDFILE"
	i=0
	while [ $i -lt 50 ]; do
		[ -S "$NB/nb.sock" ] && return 0
		[ -d "/proc/$(cat "$PIDFILE")" ] || break
		sleep 0.2; i=$((i + 1))
	done
	tail -n 20 "$NB/daemon.out" >&2
	die "the netbird daemon didn't start (log: $LOG)"
}

# Android sends each app's traffic by its own routing rules and may skip an interface it didn't make.
# This rule sends VPN addresses to the main table, where the kernel put wt0's route.
add_rule() {
	i=0
	while [ $i -lt 30 ] && ! ip -4 addr show dev wt0 2>/dev/null | grep -q 'inet '; do sleep 1; i=$((i + 1)); done
	ip rule del to "$VPN_NET" lookup main pref "$RULE_PREF" 2>/dev/null
	ip rule add to "$VPN_NET" lookup main pref "$RULE_PREF" || echo "nb: couldn't add the routing rule" >&2
}

del_rule() { ip rule del to "$VPN_NET" lookup main pref "$RULE_PREF" 2>/dev/null; true; }

stop() {
	running && netbird down >/dev/null 2>&1
	del_rule
	if [ -f "$PIDFILE" ]; then
		pid=$(cat "$PIDFILE")
		[ -n "$pid" ] && kill "$pid" 2>/dev/null
		i=0
		while [ $i -lt 25 ] && [ -d "/proc/$pid" ]; do sleep 0.2; i=$((i + 1)); done
		[ -d "/proc/$pid" ] && kill -9 "$pid" 2>/dev/null
		rm -f "$PIDFILE"
	fi
	rm -f "$NB/nb.sock"
	echo "netbird stopped"
}

cmd=${1:-status}
[ $# -gt 0 ] && shift
case "$cmd" in
	_namespace) in_namespace ;;
	start) start && echo "netbird daemon running" ;;
	up)
		start || exit 1
		netbird up "$@" || exit 1
		add_rule
		ip -br -4 addr show dev wt0 2>/dev/null
		;;
	down) netbird down; del_rule ;;
	stop) stop ;;
	restart) stop; start && echo "netbird daemon running" ;;
	status) if running; then netbird status "$@"; else echo "netbird daemon not running (start it with: nb up)"; fi ;;
	log) tail -n "${1:-50}" "$LOG" ;;
	*) start || exit 1; netbird "$cmd" "$@" ;;
esac
