# Pipa HDR GPU 输出兼容模块

适用设备：pipa，`OS4.0.8.0.XPZCNXM`，vendor `OS4.0.0.24.XPYCNXM`。安装和启动均核对设备、系统、vendor 指纹、`libgui.so` 与 `libsurfaceflinger.so` 哈希。ROM 更新后请先禁用本模块，重新确认接口。保留已安装的 `pipa_hdr_brightness`，本模块不接管亮度曲线。

## 选择安装包

三个 ZIP 共用 ID `pipa_hdr_gpu`，安装其他版本将替换当前版本。在 KernelSU 或 Magisk 管理器中选择一个安装，再重启。不要在 recovery 刷入。试用前先确认电脑能通过 ADB 访问平板。

- `out-pipa/dist/hdr-module/pipa-hdr-gpu.zip`：只调整合成输出。不动 Codec2、Composer、背光和开机属性。适用于已经有持久化 HDR10 解码器的设备。如果只在本次开机临时挂载了 Codec2，重启后不会保留该解码器。
- `out-pipa/dist/hdr-module/pipa-hdr-gpu-codec.zip`：附带已验证哈希的 Codec2 和 Profile 检查器。开机完成后，如启用了 `pipa_venus_video`，先等 Pipa MP4 Extractor 就绪，避免抢先覆盖其校验的原库。已加载测试库时只检查，不重启。原库符合条件时调用现有 `trial-device.sh` 做只读挂载，重启 Codec2 HAL 和 media 服务，可能打断刚启动的播放或录制。检测失败时尝试回滚；未知库或其他挂载不会直接覆盖。该版本不会把模式 11 的 Composer 二进制替换持久化。

- `out-pipa/dist/hdr-module/pipa-hdr-gpu-codec-composer.zip`：独立实验包 `1.1-test`，未刷入、未验证开机。额外在 `post-fs-data` 尝试只读挂载模式 11 补丁。若 Composer 已启动则跳过，不重启显示服务。挂载前写入 `/data/adb/pipa-hdr-gpu/composer-pending`，仅当本次开机完成并通过进程及显示检查后清除。如果开机失败，手动重启后标记仍在时会跳过 Composer 挂载；这不是自动重启机制。检查同目录 `composer.log` 后再决定是否清除标记。不要与模式 11 临时脚本混用。

只需要重启后自动恢复解码器时选 GPU + Codec2 版，不需要实验包。若出现 `codec-pending`，说明上一次模块未完成解码验证，后续启动跳过新挂载。先检查 `/data/adb/pipa-hdr-gpu/codec.log`，排除故障后再清理该标记。不要与另一套启动时替换相同解码库的模块一起使用。

## 临时试用（不安装，不重启）

在项目根目录，用 WSL 的 `adb.exe` 或设置 `ADB=adb`。以下命令只控制独立临时版，不会安装解码器或改变已安装的模块。试用文件保存在 `/data/adb/pipa-hdr-gpu/trial`，不参与自动启动。

```bash
bash out-pipa/external-drivers/hdr-gpu/trial.sh start
bash out-pipa/external-drivers/hdr-gpu/trial.sh status
bash out-pipa/external-drivers/hdr-gpu/trial.sh stop
```

试用期间可在同一视频切换「HDR10 真彩 → 普通 4K → HDR10 真彩」，观察暗部、肤色和高光。退出播放器、熄屏时检查 `Override: inactive` 和 `DisplayColorSetting: Unknown 258`。不要同时执行之前的手动 NATIVE 对照脚本。

## 已安装模块的控制和回滚

```bash
adb.exe shell "su -c '/system/bin/sh /data/adb/modules/pipa_hdr_gpu/control.sh status'"
adb.exe shell "su -c '/system/bin/sh /data/adb/modules/pipa_hdr_gpu/control.sh stop'"
adb.exe shell "su -c '/system/bin/sh /data/adb/modules/pipa_hdr_gpu/control.sh start'"
```

`stop` 只停止输出切换并恢复本模块接管的色彩设置，不会拆除其他挂载。永久撤销请在管理器禁用或卸载并重启。若发生意外退出，确认监听进程已停止，且之前的原始值确为 258，才可执行 `adb.exe shell "su -c 'service call SurfaceFlinger 1023 i32 258'"`。重启也会清除本次的临时设置和挂载。日志位于 `/data/adb/pipa-hdr-gpu/log`。

## 实现与限制

原生监听器通过当前 ROM 的 `SurfaceFlingerAIDL` 注册内屏 HDR 图层事件。事件到来时读取实时合成状态，而不是用历史事件猜测。只在原设置为 258、内屏开启、无第二物理显示器、输出为 `BT2100_PQ`，且同一可见 `SurfaceView` 输出图层为 BT.2020 PQ、`CLIENT` 合成时调用 `SurfaceFlinger 1023`，临时设置为 1。常规退出用图层事件去抖约 400 ms；有 HDR 时约每 5 秒复核图层，避免图层数不变时遗漏切换。无 HDR 时不持续抓取完整 dump。系统服务异常时由外层脚本检查归属和恢复标记。

这是显示器级兼容措施，生效期间同屏 UI 也受影响，不是逐图层着色器或经校准的 PQ 硬件实现。`SurfaceView` 是视频的近似识别条件；其他应用的同类 PQ 图层也可能触发。单独的 HLG、SDR、TextureView、DEVICE 直出不在本版范围。不修改全局持久化设置，不重启 SurfaceFlinger 或 Zygote。

## 构建与验证

`bash out-pipa/external-drivers/hdr-gpu/build.sh` 使用 NDK `29.0.13113456`。加 `--with-codec` 还需 JDK、SDK 36、Build Tools 36.0.0 及 `out-pipa/codec-build/libpipa_v4l2_codec2.so`。可通过 `ANDROID_HOME` 和 `ANDROID_NDK_HOME` 指定位置。

各构建选项仅生成对应的 ZIP。构建实验包时先运行 `python3 out-pipa/external-drivers/composer-mode11/build.py`，再运行 `bash out-pipa/external-drivers/hdr-gpu/build.sh --with-composer`，需要与 `--with-codec` 相同的依赖。

实机日志在 `out-pipa/codec-build/live/gpu.6My0Kv/`：

- 重启前：`final-check.log`、`restart.log`、`uncovered.log` 记录了临时 Composer 与 Codec2 下的 B 站 4K PQ 测试。HDR 背光保留，完全遮挡后恢复默认输出，移除遮挡后再次触发。
- KernelSU 刷入 GPU + Codec2 1.0 并重启后：`boot-check.log`、`postboot-codec.log` 记录了原版 Composer、监听器启动、HEVC Profiles `[1, 2, 4096]`、MP4 插件与 HDR 背光配置。无 HDR 图层时未接管输出，设置为 258。此组合尚未复测 B 站 HDR 与 SDR 切换，也未做面板色度仪验证。
