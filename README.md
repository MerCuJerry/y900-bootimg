# y900-bootimg

适用于已解锁、使用 96 MiB Android v4 启动分区、空 ramdisk、内核内嵌 initramfs 的 Lenovo Y900。保留的原厂 VBMeta 无法认证新内核。单分区覆盖不具备断电原子性，请另存原厂备份并准备外部救援方式。

## 安装和配置

在本目录用 `makepkg -si` 安装。无需初始化。**安装后，pacman 安装或升级包含 `boot/Image` 的包时自动刷写目标分区。** 仅更新模块包或手动复制 Image 不触发钩子。建议先安装设备包，再更新内核与匹配模块。

默认配置位于 `/etc/y900-bootimg.conf`。脚本以 root 身份加载该文件，只允许 root 修改。升级时若出现 `.pacnew`，请合并配置。旧版保存的 stock.img 不再自动使用。

```bash
kernel=/boot/Image
template=/dev/disk/by-partlabel/boot_b
device=/dev/disk/by-partlabel/boot_b
```

- `kernel` 指向未压缩 ARM64 Image。修改路径时同步调整两个 pacman hook 的 Target。
- `template` 可指向启动分区、完整 boot.img 或从该镜像提取的独立 VBMeta。不要使用系统 vbmeta 分区。模板读取失败时停止。
- `device` 是写入目标，仅接受 boot_b 或 boot_a。**将 device 改为 boot_a 可能覆盖 Android**。只想从 boot_a 读取时仅修改 template。

可选的固定模板可从可信镜像提取，再将 template 改为输出路径。

```sh
sudo avbtool extract_vbmeta_image --image stock.img --output /etc/y900-boot.vbmeta
```

## 操作与恢复

- `sudo y900-bootimg build` 仅生成并校验 /boot/boot.img，不写启动分区。
- `sudo y900-bootimg update` 读取目标快照，组装并比对内核和 VBMeta。镜像变化时备份旧分区、刷写并回读。手动更新不备份模块。
- `sudo y900-bootimg rollback` 校验并写回当前目标对应的 previous.img，不依赖模板或内核文件。需另行恢复匹配的模块。

boot_b 的状态目录是 `/var/lib/y900-bootimg/`，boot_a 使用其下的 `boot_a/`。pacman 事务前按运行中内核版本备份模块到状态目录的 `modules/`，同版本只保留首次副本。连续升级未重启时，运行中的内核可能与上一份分区不同。

写入、刷新缓存或回读比对失败时，自动尝试一次回退。先校验备份 SHA-256 与镜像结构，再写回并逐字节回读。恢复成功后清除 `pending`，更新仍返回失败。pacman 不会撤销已安装的包，重启前需恢复与旧内核匹配的模块。

回退失败会保留 `pending` 并阻止后续更新。**不要重启**。检查设备和备份后手动执行 `sudo y900-bootimg rollback`。断电或进程被终止时无法保证自动回退，若已无法启动，需外部救援。

## 验证

安装 android-tools 和 Python 3 后用 `bash tests/update.sh` 检查三种来源、损坏模板、重复更新、恢复及回读失败。仅使用临时文件。故障注入覆盖写入错误、刷新错误、回读不一致、备份损坏和回退失败。
