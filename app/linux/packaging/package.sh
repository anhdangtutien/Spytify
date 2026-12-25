#!/bin/bash
# Packs the release bundle as a portable .tar.gz and a .deb.
# Usage: app/linux/packaging/package.sh <output dir>, after `flutter build linux --release`.
set -euo pipefail

OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
LINUX="$(cd "$(dirname "$0")/.." && pwd)"
APP="$LINUX/.."
BUNDLE="$APP/build/linux/x64/release/bundle"
VERSION="$(sed -nE 's/^version: *([^+[:space:]]+).*/\1/p' "$APP/pubspec.yaml")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for file in spytify lib/libferrum_core.so lib/libapp.so lib/libflutter_linux_gtk.so data/spytify.png; do
  test -f "$BUNDLE/$file" || { echo "missing $file" >&2; exit 1; }
done

# Portable: unpack anywhere and run Spytify.sh.
mkdir "$WORK/Spytify"
cp -a "$BUNDLE/." "$WORK/Spytify/"
cat > "$WORK/Spytify/Spytify.sh" <<'SH'
#!/bin/sh
exec "$(dirname "$(readlink -f "$0")")/spytify" "$@"
SH
chmod 755 "$WORK/Spytify/Spytify.sh"
tar -C "$WORK" --owner=0 --group=0 -czf "$OUT/Spytify_${VERSION}_linux-x64-portable.tar.gz" Spytify

DEB="$WORK/deb"
mkdir -p "$DEB/DEBIAN" "$DEB/opt" "$DEB/usr/bin" "$DEB/usr/share/applications" "$DEB/usr/share/icons"
cp -a "$BUNDLE" "$DEB/opt/Spytify"
ln -s /opt/Spytify/spytify "$DEB/usr/bin/spytify"
cp "$LINUX/packaging/spytify.desktop" "$DEB/usr/share/applications/"
cp -r "$LINUX/icons/hicolor" "$DEB/usr/share/icons/"
chmod -R u=rwX,go=rX "$DEB"
cat > "$DEB/DEBIAN/control" <<CONTROL
Package: spytify
Version: $VERSION
Section: sound
Priority: optional
Architecture: amd64
Depends: libc6, libstdc++6, libgtk-3-0t64 | libgtk-3-0, libasound2t64 | libasound2, xdg-utils
Installed-Size: $(du -sk "$DEB/opt" | cut -f1)
Maintainer: Spytify <spytifycorp@gmail.com>
Homepage: https://www.spytify.stream
Description: Listen to music with friends
CONTROL
dpkg-deb --root-owner-group --build "$DEB" "$OUT/Spytify_${VERSION}_amd64.deb"

cd "$OUT"
sha256sum -- *.tar.gz *.deb > SHA256SUMS-linux.txt
