#!/data/data/com.termux/files/usr/bin/sh
# Installs netbird for rooted Android from Termux:
#   curl -fsSL https://raw.githubusercontent.com/OpenJarvisProject/netbird-termux/main/install.sh | sh
# NB_VERSION=0.86.1 picks a version instead of the latest.
set -eu
REPO=https://raw.githubusercontent.com/OpenJarvisProject/netbird-termux/main
NB=/data/adb/netbird
die() { echo "install: $*" >&2; exit 1; }

[ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ] || die "run this in Termux"
su -c id </dev/null 2>/dev/null | grep -q 'uid=0' || die "root isn't available (allow Termux in Magisk/KernelSU/APatch, then run this again)"

case "$(uname -m)" in
	aarch64|arm64) arch=arm64 ;;
	armv7*|armv8l|arm*) arch=armv6 ;;
	x86_64) arch=amd64 ;;
	*) die "unsupported CPU: $(uname -m)" ;;
esac

need=""
command -v curl >/dev/null || need="$need curl"
[ -x "$PREFIX/bin/unshare" ] || need="$need util-linux"
command -v sha256sum >/dev/null || need="$need coreutils"
if [ -n "$need" ]; then echo "installing:$need"; pkg install -y $need </dev/null; fi

ver=${NB_VERSION:-}
if [ -z "$ver" ]; then
	ver=$(curl -fsSL https://api.github.com/repos/netbirdio/netbird/releases/latest | sed -n 's/.*"tag_name": *"v\{0,1\}\([^"]*\)".*/\1/p' | head -n 1)
	[ -n "$ver" ] || die "couldn't find the latest netbird version (set NB_VERSION)"
fi
ver=${ver#v}
tmp=$(mktemp -d "$PREFIX/tmp/netbird.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
base=https://github.com/netbirdio/netbird/releases/download/v$ver
tar=netbird_${ver}_linux_$arch.tar.gz
echo "downloading netbird $ver ($arch)"
curl -fL --progress-bar --connect-timeout 20 --retry 3 -o "$tmp/$tar" "$base/$tar" || die "couldn't download $base/$tar"
curl -fsSL -o "$tmp/sums" "$base/netbird_${ver}_checksums.txt" || die "couldn't download the checksums"
(cd "$tmp" && grep " $tar\$" sums | sha256sum -c - >/dev/null) || die "checksum mismatch for $tar"
tar -xzf "$tmp/$tar" -C "$tmp" netbird
curl -fsSL -o "$tmp/nb-root.sh" "$REPO/nb-root.sh"
curl -fsSL -o "$tmp/nb" "$REPO/nb"

running=no
[ -x "$PREFIX/bin/nb" ] && su -c "[ -f $NB/daemon.pid ] && [ -d /proc/\$(cat $NB/daemon.pid) ]" </dev/null 2>/dev/null && running=yes
[ $running = yes ] && "$PREFIX/bin/nb" stop </dev/null >/dev/null 2>&1 || true
su -c "mkdir -p $NB/state && chmod 700 $NB && cp '$tmp/netbird' '$tmp/nb-root.sh' $NB/ && chmod 700 $NB/netbird && chmod 600 $NB/nb-root.sh" </dev/null || die "couldn't install into $NB"
cp "$tmp/nb" "$PREFIX/bin/nb" && chmod 755 "$PREFIX/bin/nb"
# `netbird ...` works too, the same as `nb ...`.
ln -sf "$PREFIX/bin/nb" "$PREFIX/bin/netbird"
[ $running = yes ] && nb up </dev/null >/dev/null 2>&1 || true

echo "netbird $ver installed. Connect with:"
echo "  nb up                         (prints a login link)"
echo "  nb up --setup-key <KEY>       (a key from the Netbird dashboard)"
echo "  add -m https://your.server    if you host Netbird yourself"
