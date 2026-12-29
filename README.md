# y900-bootimg

适用于已解锁的 Lenovo Y900。要求 96 MiB Android v4 启动分区、空 ramdisk、未压缩 ARM64 Image 和内嵌 initramfs。保留原厂 VBMeta 不能认证新内核。单分区写入无法保证断电安全，请另存原厂备份并准备外部救援。

## 安装和配置

在本目录用 `makepkg -si` 安装。**先安装或升级本工具，再单独升级内核。** 新版钩子需要在内核包替换文件前保存快照。pacman 安装或升级含 `boot/Image` 的包时自动刷写目标分区。单独更新模块或手动复制文件不会触发。

默认配置位于 `/etc/y900-bootimg.conf`。脚本以 root 身份加载，只允许 root 修改。升级时注意合并 `.pacnew`。

```bash
kernel=/boot/Image
template=/dev/disk/by-partlabel/boot_b
device=/dev/disk/by-partlabel/boot_b
```

- `kernel` 指向未压缩 Image。修改路径时同步调整两个 pacman hook 的 Target。
- `template` 可指向启动分区、完整 boot.img 或从 boot.img 提取的独立 VBMeta。必须包含 boot 哈希描述符。不要使用系统 vbmeta 分区。
- `device` 仅接受 boot_b 或 boot_a。**将 device 改为 boot_a 可能覆盖 Android**。只想读取 boot_a 时仅修改 template。

可从可信镜像提取固定模板，再将 template 改为输出路径。

```sh
sudo avbtool extract_vbmeta_image --image stock.img --output /etc/y900-boot.vbmeta
```

## 操作与备份

- `sudo y900-bootimg build` 仅生成并校验 /boot/boot.img。
- `sudo y900-bootimg update` 组装并比较镜像。相同则跳过，比较出错则停止。发生变化时先保存当前分区与对应模块，再刷写。
- `sudo y900-bootimg rollback` 校验并恢复当前目标的上一份已发布备份，不依赖模板或新内核文件。旧版 previous.img 在首次发布新备份前仍可恢复。

boot_b 状态目录为 `/var/lib/y900-bootimg/`，boot_a 使用其下的 `boot_a/`。每个目标独立轮换 backups/A、backups/B 两个目录。校验成功后原子切换 previous 链接。A、B 是备份代次，与 Android 启动槽无关。

pacman 事务前从目标分区内核的 Linux 版本字符串确定 release，暂存镜像、摘要和对应模块到 staged。要求版本唯一且对应模块目录包含非空 modules.order。原厂 Android 内核允许没有本地模块。事务后核对新内核的模块目录和原分区内容，避免连续升级时备份运行中旧内核的模块。事务后若在发布前失败，原模块可能仍在 staged 中。

## 故障恢复

每次写入前核对已固定的 SHA-256，创建 pending 并同步。写入后刷新缓存，回读整个分区与原摘要比对。更新写入、刷新或回读失败时自动尝试一次回退。恢复成功后清除 pending 并同步，更新仍返回失败。

**回退失败或发现 pending 时不要重启。** 检查目标设备、备份和错误原因，确认后执行手动回退。写入中断可能需要外部救援。

pacman 不会撤销已安装的包。工具不覆盖 pacman 管理的模块目录。恢复后根据提示的 release，重启前核对 `/usr/lib/modules/<release>/`。缺失时从当前目标的 `previous/modules/<release>/` 恢复对应目录，并执行 `depmod <release>`。旧版备份的模块另存于 `modules/<release>/`。

## 验证

安装 android-tools 和 Python 3 后使用 `bash tests/update.sh`。测试仅操作临时文件，覆盖镜像边界、比较错误、备份切换中断、摘要不一致、回退失败和连续升级。无法据此确认实机可启动。
