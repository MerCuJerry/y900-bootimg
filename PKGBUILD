pkgname=y900-bootimg
pkgver=0.5.0
pkgrel=1
pkgdesc='Automatic boot partition updates for Lenovo Y900 Linux'
arch=(aarch64)
depends=(android-tools python bash coreutils diffutils grep systemd util-linux)
backup=(etc/y900-bootimg.conf)

check() {
    bash "$startdir/tests/update.sh"
}

package() {
    install -Dm644 "$startdir/validate.py" "$pkgdir/usr/lib/y900-bootimg/validate.py"
    install -Dm755 "$startdir/y900-bootimg" "$pkgdir/usr/bin/y900-bootimg"
    install -Dm644 "$startdir/y900-bootimg.conf" "$pkgdir/etc/y900-bootimg.conf"
    install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" "$startdir"/hooks/*.hook
}
