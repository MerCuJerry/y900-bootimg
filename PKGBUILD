# Maintainer: MerCuJerry <mercujerry@gmail.com>

pkgname=y900-bootimg
pkgver=0.6.0
pkgrel=1
pkgdesc='Android boot image backup and kernel update hooks for the Lenovo Y900'
arch=('aarch64')
url='https://github.com/MerCuJerry/y900-bootimg'
license=('MIT')
depends=(
    'android-tools'
    'bash'
    'coreutils'
    'diffutils'
    'grep'
    'python'  # Required by the boot image tools, optional in android-tools.
    'systemd'
    'util-linux'
)
backup=("etc/$pkgname.conf")
source=(
    "$pkgname"
    "$pkgname.conf"
    "05-$pkgname.hook"
    "95-$pkgname.hook"
    'validate.py'
    'test-images.py'
    'test-update.sh'
    'LICENSE'
)
sha256sums=('a37d3772d51d43c0f8467119d275445a8a9c8e8a44632e34133acf381c15572c'
            'cb606ce1591b1546cfb648e2f43cee3e14a3f4810284d67e91a3be59dba44125'
            '2051b5ea70a3812e5a9361a4e4b66ea85d3fba454148f0214a0956fdbd71978c'
            '708f6ec0ded608a0121eb237fc2fec8012082c8f685d42248b0d2fc89d791ead'
            'fcdb86e881ed0c4d99dbe72f1997c2f42eb6e505f1954324f352bf35c0a8bfe4'
            '8d70734a20679ce025a183c13043674e1b390b693689b80d189a65fc71e41015'
            '8e110eee8089367f10f4a337a602053e2cb2784e9f56f0152ada5933fefa72ad'
            '99664aeae6ab6c7ba1c22c20d7931ee2d225dae870409acfc13ca4ccd404f1eb')

check() {
    bash test-update.sh
}

package() {
    install -Dm755 "$pkgname" "$pkgdir/usr/bin/$pkgname"
    install -Dm644 "$pkgname.conf" "$pkgdir/etc/$pkgname.conf"
    install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" \
        "05-$pkgname.hook" "95-$pkgname.hook"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
