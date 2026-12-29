pkgname=y900-bootimg
pkgver=0.5.0
pkgrel=2
pkgdesc='Automatic boot partition updates for Lenovo Y900 Linux'
arch=(aarch64)
# android-tools lists Python as optional, but its boot image tools require it.
depends=(android-tools python bash coreutils diffutils grep systemd util-linux)
backup=(etc/y900-bootimg.conf)

check() {
    bash "$startdir/tests/update.sh"
}

package() {
    install -Dm755 "$startdir/y900-bootimg" "$pkgdir/usr/bin/y900-bootimg"
    install -Dm644 "$startdir/y900-bootimg.conf" "$pkgdir/etc/y900-bootimg.conf"
    install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" "$startdir"/hooks/*.hook
}
