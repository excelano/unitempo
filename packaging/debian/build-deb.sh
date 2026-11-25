#!/bin/sh
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "${here}/../.." && pwd)
app="${root}/app"
outdir="${root}/dist"

[ $# -eq 0 ] || { echo "usage: build-deb.sh" >&2; exit 2; }

version=$(sed -n 's/^version: *\([0-9][0-9.]*\).*/\1/p' "${app}/pubspec.yaml")
[ -n "$version" ] || { echo "build-deb.sh: no version in app/pubspec.yaml" >&2; exit 1; }
changelog_version=$(sed -n '1s/^[^(]*(\([^)]*\)).*/\1/p' "${here}/changelog")
[ "$changelog_version" = "$version" ] || {
    echo "build-deb.sh: the changelog's newest entry is ${changelog_version:-unreadable}," \
         "and app/pubspec.yaml says ${version}" >&2
    exit 1
}
[ -f "${app}/google_oauth.json" ] || {
    echo "build-deb.sh: app/google_oauth.json is missing; Google sign-in needs it" >&2
    exit 1
}

arch=$(dpkg-architecture -qDEB_HOST_ARCH)
case "$arch" in
    amd64) bundle="${app}/build/linux/x64/release/bundle" ;;
    arm64) bundle="${app}/build/linux/arm64/release/bundle" ;;
    *) echo "build-deb.sh: no Flutter build for ${arch}" >&2; exit 1 ;;
esac

(cd "$app" && flutter build linux --release --dart-define-from-file=google_oauth.json) >&2

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
chmod 0755 "$stage"

doc="${stage}/usr/share/doc/unitempo"
icons="${stage}/usr/share/icons/hicolor"
mkdir -p "${stage}/DEBIAN" "${stage}/usr/bin" "${stage}/usr/lib" \
    "${stage}/usr/share/applications" "${icons}/scalable/apps" "${icons}/256x256/apps" "$doc"

cp -r "$bundle" "${stage}/usr/lib/unitempo"
ln -s ../lib/unitempo/unitempo "${stage}/usr/bin/unitempo"
install -m 0644 "${root}/packaging/linux/com.excelano.unitempo.desktop" "${stage}/usr/share/applications/"
install -m 0644 "${app}/linux/icons/com.excelano.unitempo.svg" "${icons}/scalable/apps/"
install -m 0644 "${app}/linux/icons/com.excelano.unitempo.png" "${icons}/256x256/apps/"
install -m 0644 "${here}/copyright" "${doc}/copyright"
install -D -m 0644 "${here}/lintian-overrides" "${stage}/usr/share/lintian/overrides/unitempo"
gzip -9nc "${here}/changelog" > "${doc}/changelog.gz"

strip --strip-unneeded "${stage}/usr/lib/unitempo/unitempo" "${stage}"/usr/lib/unitempo/lib/*.so
find "$stage" -type d -exec chmod 0755 {} +
find "${stage}/usr" -type f -exec chmod go-w {} +

sed -e "s/@VERSION@/${version}/" -e "s/@ARCH@/${arch}/" \
    -e "s/@SIZE@/$(du -ks "${stage}/usr" | cut -f1)/" \
    "${here}/control.in" > "${stage}/DEBIAN/control"

(
    cd "$stage"
    find . -type f ! -path './DEBIAN/*' -printf '%P\0' | sort -z | xargs -0 md5sum > DEBIAN/md5sums
)
chmod 0644 "${stage}/DEBIAN/md5sums"

mkdir -p "$outdir"
deb="${outdir}/unitempo_${version}_${arch}.deb"
dpkg-deb --root-owner-group --build "$stage" "$deb" >/dev/null
echo "$deb"
