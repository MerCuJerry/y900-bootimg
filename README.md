# y900-bootimg

为已解锁的 Lenovo Y900 组装并写入 96 MiB Android v4 启动分区。要求空 ramdisk、未压缩 ARM64 Image 和内嵌 initramfs。沿用的原厂 VBMeta 无法认证新内核。请另存原厂镜像并准备外部救援。

## 使用

在本目录用 `makepkg -si` 安装。打包直接使用本地源码。修改 `source` 中的文件后，用 `updpkgsums` 更新校验和。`android-tools` 将 Python 列为可选依赖，但组装和校验需要的三个工具均由 Python 3 运行，因此本包显式依赖 `python`。

**首次使用前编辑 `/etc/y900-bootimg.conf`。** 默认留空 `device` 和 `template`。备份必须指定 `device`，刷写还需指定 `template`。未配置时命令和钩子会在访问分区前报错退出。

请先单独安装本工具并完成配置。pacman 安装、升级或降级包含 `boot/Image` 的包时，PreTransaction 钩子调用 `check`，检查失败会中止整个事务。事务成功后，PostTransaction 钩子调用 `flash`。刷写失败不会撤销已完成的包事务。

- `sudo y900-bootimg check` 只读检查配置、板型、目标分区、备份目录和模板可用性。若存在 pending，则核对恢复目标和备份摘要。首次安装前允许 Image 尚不存在，镜像内容在刷写阶段校验。

- `sudo y900-bootimg backup` 校验并备份当前启动分区。临时文件同步、SHA-256 校验和分区比对成功后，原子替换唯一备份。
- `sudo y900-bootimg flash` 组装临时镜像并校验。内容相同则跳过。内容变化时先备份，再写入、刷新缓存、回读整分区，与组装时固定的 SHA-256 比对。

配置文件 `/etc/y900-bootimg.conf` 由 root 加载。升级时合并可能生成的 `.pacnew`。以下示例适用于从 boot_b 启动 Linux 的设备。

```bash
kernel=/boot/Image
template=/dev/disk/by-partlabel/boot_b
device=/dev/disk/by-partlabel/boot_b
backup=/boot/boot.img.bak
```

- `template` 支持启动分区、完整 boot.img 或从启动镜像提取的独立 VBMeta。要求包含 boot 哈希描述符。只想从 boot_a 读取时仅修改 template。
- `device` 仅接受 boot_b 或 boot_a。**写入 boot_a 可能覆盖 Android。**
- `backup` 指向专用文件，父目录须存在。每次成功备份覆盖上一次，切换目标分区时建议同时更换备份路径。
- 修改 kernel 路径时同步调整两个钩子的 Target。

## 更新失败

**不要重启。工具不会自动回退。** 检查错误，通过 pacman 降级到已知可用的 linux-y900 包。降级安装会再次触发刷写。确认分区回读校验成功后再重启。

所有目标共用 `/var/lib/y900-bootimg/pending`。刷写前原子写入目标分区标签和备份 SHA-256。标记存在时拒绝覆盖备份，只有原目标允许重刷。重刷时校验原备份并从中提取 VBMeta，使用当前安装的 Image 重建镜像。回读成功后清除标记。备份损坏或丢失时停止，勿强行删除标记。

升级前请用旧版完成未结束的刷写。旧标记缺少目标分区或摘要，新版会停止操作并保留原备份。

## 验证

`validate.py` 仅用于仓库测试，不随包安装。ARM64 PE 节布局等深度检查只在测试时执行。安装 android-tools 和 Python 3 后用 `bash test-update.sh` 检查三种模板、镜像结构、单份备份覆盖、写入失败和降级重刷。测试只使用临时文件。
