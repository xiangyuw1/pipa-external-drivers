# pipa Composer 模式 11 对照测试

仅适用于 pipa 的 `OS4.0.8.0.XPZCNXM`，vendor 指纹须为 `Xiaomi/pipa/miproduct:17/CP2A.260605.016/OS4.0.0.24.XPYCNXM:user/release-keys`。需要已授权的 ADB、`su` 及 init 所在的挂载命名空间。此 ZIP 在电脑上解压使用，不能在 Magisk、KernelSU 或 recovery 中刷入。

## 改动范围

实机 `vendor.qti.hardware.display.composer-service` 的文件偏移 `0xbe14` 从 `03` 改为 `19`。`BT2100_PQ`（11）复用模式 10 和 13 的 `BT2020_RGB` 分支。模式 12（HLG）、传递函数、HDR 元数据、背光和 Codec2 均未修改。

| 文件 | SHA-256 |
| --- | --- |
| 原版 | `ec68b112734b45fdaa085947437bf3eb41462c019232b679ca697e16d80a8aca` |
| 测试版 | `849e9a662395f75e9e0d321a0552013116f707e0ce33fd298e4b14845eaabadc` |

## 操作

**先保存工作并停止播放。** 切换和恢复 Composer 均可能短暂黑屏。此 ROM 会连带重启 SurfaceFlinger 和 Zygote，应用会退出。建议保持 USB 连接。脚本不改写 vendor 分区，不安装开机模块。

进入解压得到的 `pipa-mode11` 目录，使用 Bash。WSL 默认调用 `adb.exe`，原生 Linux 可先运行 `export ADB=adb`。

1. 运行 `bash trial.sh preflight`。只读检查应显示 `Mount: none`、`Composer: stock`、`Running Composer matches target` 和 `Preflight OK`。
2. 运行 `bash trial.sh apply`。脚本核对包内校验和，将一个只读 tmpfs 文件临时挂到 Composer 路径，然后请求 init 重启服务。等待 `Mount: active`、`Composer: trial`、`Last result: ready` 和 `Running Composer matches target`。
3. 重新打开 B 站，播放同一条 HDR10 真彩视频。可随时运行 `bash trial.sh check` 查看进程、挂载和显示模式。`ready` 只表示启动检查通过。
4. 运行 `bash trial.sh rollback`。应看到 `Mount: none`、`Composer: stock`、`Last result: rolled-back` 和 `Running Composer matches target`。原版已经运行时不会重复重启服务。

## 异常恢复

切换操作在设备端独立会话中运行。挂载后若进程或显示检查失败，脚本会尝试自动卸载并恢复原版。断开 ADB 不会触发回滚。重连后用 `bash trial.sh check` 查看实际状态，用 `bash trial.sh log` 查看上次切换日志。日志、状态和锁文件位于 `/data/adb/pipa-mode11/`，无需开机脚本。

如果出现 `rollback-incomplete`、持续黑屏或进程被强制终止，使用 `adb.exe reboot` 或长按电源键重启。重启会清除所有临时挂载，**也可能清除另行挂载的 Codec2 测试版**。正常对照请优先使用本包的 `rollback`，它只处理 Composer。

## 如何判读

固定视频时间点、亮度和合成路径。进入 HDR 后确认 `Current color mode` 为 `BT2100_PQ (11)`。对比本次播放新产生的日志和 DRM 快照，预期模式 11 的警告消失，连接器 `Colorspace` 从 0 变为 9（`BT2020_RGB`），HDR EOTF 保持 2，主平面不再请求额外的 BT.2020 到 BT.709 矩阵。PQ 到 PQ 时 LUT 旁路可以正常出现。

这些指标反映软件提交的状态，无法确认 DPU 执行了变换或面板正确显示 PQ。画面发灰是否改善需要实测。

## 从工作区构建

在项目根目录运行 `python3 out-pipa/external-drivers/composer-mode11/build.py`。输入为 `out-pipa/codec-build/composer/composer.elf`。脚本校验两份哈希、单字节差异及 14 个模式分支，输出 `out-pipa/dist/hdr-module/pipa-mode11/` 和同名 ZIP。请从产物目录运行 `trial.sh`。
