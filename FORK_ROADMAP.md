# Fork 演进路线图与维护准则

本文档定义本 Fork 的阶段目标、持续跟进上游的最小维护面准则、鸿蒙（HarmonyOS / OpenHarmony）实现方案，以及 M1 / M2 独立扩展模块与上游挂载点清单。所有路径均为仓库相对路径。

## 1. 项目目标与里程碑

| 里程碑 | 状态 | 目标与关键能力 |
| --- | --- | --- |
| **M1** | 进行中 | **桌面版应用代理 + 关闭窗口释放内存**：应用代理仅在桌面端暴露入口与运行时编译（手机端保留访问控制），支持按应用跨订阅选择节点、策略组或整条订阅并动态合成配置（全局 / 单订阅作用域、运行中进程/可执行文件/连接记录选择、桌面端智能选择、自定义分流规则与配置指纹）；关闭窗口到托盘时卸载 UI 树、清空图片与图标缓存、关闭 DWM Blur、在 Windows 上将 `FLUTTERVIEW` 缩零并执行堆/工作集回收（macOS 调用 `malloc_zone_pressure_relief`，Linux 调用 `malloc_trim`），且释放前后与恢复后的任务栏托盘菜单保持 100% 一致。 |
| **M2** | 进行中 | **类 ClashX 全桌面端强托盘菜单**：在 Windows、macOS、Linux 上统一启用策略组切换 + 实时延迟展示 + 一键测速、多订阅切换与更新（当前远程订阅更新 / 全部远程订阅更新）、应用代理模式快切、Allow LAN 开关、关闭全部活动连接与重启内核，显著降低对主窗口的依赖。 |
| **M3** | 规划中 | **全局多订阅同时启用与聚合管理**：将 M1 的跨订阅路由能力从应用代理扩展到全局多订阅并存、跨订阅节点聚合、策略组统一编排与各订阅独立更新/健康检查。 |
| **M4** | 规划中 | **鸿蒙支持（HarmonyOS / OpenHarmony，`ohos`）**：锁定 **Flutter for HarmonyOS（`flutter_flutter`）** 路线，默认零改动复用上游 `concord/bins/ohos` 内核库与鉴权 Unix Domain Socket JSON-RPC 协议，参考 `Ive4/FlClashX` 实现 `VpnExtensionAbility`、`dataTransfer` 长时任务与 `LowMemoryKill` 保活及自动恢复架构。 |
| **M5** | 进行中 | **iOS 支持（`Runner` + `PacketTunnel` Network Extension）**：零改动复用上游 `concord/bins/ios` 静态库（44 MiB / 6 MiB 内存看门狗预算），通过 App Group 共享容器与鉴权 `concord-ipc/1` Unix socket 在主应用与扩展间切换控制通道；含 `lib/core/ios/`、`lib/manager/ios_manager.dart`、`ios/` Xcode 双目标工程、`tool/build_ios.sh` 与单元测试。为使 iOS 目标可编译，在 `plugins/native/rust/`（`Cargo.toml`、`hotkey/mod.rs`、`ipc/mod.rs`）排除桌面专用依赖，并在 `plugins/setup/setup_hooks/lib/src/target.dart` 增加 `OS.iOS` Rust 三元组映射。 |

## 2. 持续跟进上游的最小维护面架构准则

1. **零底层 / 子模块分叉**
   - `concord/`、`plugins/prism_ui/`、`plugins/native/`、`windows/`、`linux/`、`macos/`、`AGENTS.md`、`README.md`、`.agents/` 原则上保持 **0 改动**。
   - 仅当平台能力无法通过纯 Dart / FFI 胶水或增量目录完成时，才评估最小必要补丁并记录原因。
2. **独立扩展模块 + 极薄挂载点**
   - 新能力优先落入独立文件/目录，上游文件仅保留 1~5 行委托调用、注册导出或状态接线。
   - 不顺手重构、重命名或格式化无关上游代码，确保每次 `merge` / `rebase` 的冲突面收敛在少量明确文件内。
3. **模型与本地化增量规则**
   - Freezed 模型仅在类末尾追加带 `@Default(...)` 的字段，保持旧配置 JSON 向前兼容（例如 `Config.appProxyProps`、`AppSettingProps.releaseMemoryOnClose`、`TrayState.extras`）。
   - ARB 词条在 7 个语言文件（`arb/intl_{en,zh,ja,ru,fr,es,ko}.arb`）末尾集中追加，避免穿插修改上游词条；参数化词条在 `arb/intl_en.arb` 补充 `@key` 占位符定义。
   - 不手改生成文件，不提交无关的 `generated` 文件改动，以及 `windows/linux/macos/flutter/generated_*` 等因平台环境产生的换行符或空白噪音。
4. **标准上游同步流程**

```bash
git fetch upstream
git merge upstream/main # 或 git rebase upstream/main
flutter pub get
flutter gen-l10n
dart run build_runner build --delete-conflicting-outputs
```

同步后执行专属回归与仓库约束检查：

- 应用代理：`test/common/app_proxy_compiler_test.dart`、`test/common/app_proxy_compose_test.dart`、`test/common/app_proxy_multisub_test.dart`（多订阅 / UDP 守卫 / 过滤器 / 子规则 / 锚点与路径规范化回归测试）、`test/providers/app_proxy_test.dart`、`test/views/app_proxy_view_test.dart`
- 窗口释放与托盘：`test/manager/window_release_test.dart`、`test/common/tray_menu_test.dart`、`test/common/tray_clashx_test.dart`
- 架构与词条门禁：`test/lint/`、`test/l10n/`

## 3. 鸿蒙端（M4）实现方案

M4 锁定 **Flutter for HarmonyOS（`flutter_flutter`）** 方案，以零分叉复用上游 `concord/bins/ohos` 为前提，参考 `Ive4/FlClashX` 的鸿蒙 `VpnExtensionAbility`、`dataTransfer` 长时任务与 `LowMemoryKill` 保活恢复实践落地。

### 3.1 内核层（直接复用上游 `concord/bins/ohos`，默认 0 分叉）

- **构建入口**：`concord/bins/ohos/Cargo.toml`（package `concord-ohos`，目标三元组 `aarch64-unknown-linux-ohos`，打包产物 `libconcord.so`；`cfg(target_env = "ohos")` 下自动启用 `concord-ffi` 的 `listen` 特性）。
- **平台适配**：`concord/bins/ohos/src/abi.rs` 使用 `HostProfile::ohos()` 并将日志接入 `concord/bins/ohos/src/hilog.rs`（`hilog_ndk.z`）。
- **导出的 C ABI**：
  - `concord_start()`（`concord/bins/ohos/src/abi.rs`）
  - `concord_set_platform_host(ConcordOhosHost*)`（`concord/bins/ohos/src/abi.rs`）
  - `concord_adopt_fd(fd)`（`concord/crates/ffi/src/abi.rs`）
  - `concord_listen(path, token)` / `concord_listen_stop()`（`concord/crates/ffi/src/listen.rs`）
- **宿主回调**：`concord/bins/ohos/src/platform.rs` 定义 `ConcordOhosHost { context, protect, release }`，显式支持将 `protect` 置为 `null`（当 VPN 已排除自身包名/进程网络时，内核将每个出口 socket 视为已保护）。
- **跨进程 IPC**：通过鉴权 Unix Domain Socket 承载 JSON-RPC，适配 `VpnExtensionAbility` 与 UI 进程隔离，直接复用桌面端 `lib/core/api/channels/socket_channel.dart`。

### 3.2 进程被杀（`LowMemoryKill`）与后台保活恢复方案（参考 `Ive4/FlClashX`）

1. **`VpnExtensionAbility` 进程隔离与低阻塞隧道**
   - 由独立 VPN 进程持有 `@kit.NetworkKit` 创建的 TUN fd（通过 `concord_adopt_fd(tunFd)` 交给内核）及 `libconcord.so`。
   - 优先调用 `protectProcessNet()` 并将 `ConcordOhosHost.protect` 设为 `null`，避免高频 socket 保护请求跨线程阻塞 ArkTS 线程；对虚拟 DNS 显式补 `/32` 路由，防止排除私网段后 DNS 不可达。
2. **主动内存压制 + Concord 内存预算控制**
   - 在 `VpnExtensionAbility` 订阅 `onMemoryLevel` 内存压力回调，并在 UI 退到后台时触发原生内存回收（`malloc_trim` / 清理缓存）；Flutter UI 侧退后台同步清理图片与图标缓存。
   - **关键发现**：`concord/crates/engine/src/host.rs` 中 `HostProfile::ohos()` 目前直接复用 `HostProfile::android()` 的无上限 `ResourceProfile::default()`，而同文件的 `HostProfile::ios()` 已内置面向系统杀 VPN 扩展的 `ResourceProfile`（`MemoryBudget`、`tcp_flows`、`udp_flows`、`tcp_buffers`、`pool_chunks`、`dns_cache_entries`、`quic_windows`、`naive_h2_windows` / `h2_windows`）。M4 实测鸿蒙 VPN 扩展内存红线后，优先向上游提交极小 PR 为 `HostProfile::ohos()` 补齐有界 `ResourceProfile`，避免长期维护 `concord/` 分叉。
3. **`EntryAbility` 的 `dataTransfer` 长时任务保活**
   - 由 `UIAbility`（`EntryAbility`）申请 `dataTransfer` 长时任务并上报真实累计流量（严禁伪造进度）。
   - **仅在用户主动停止或正常销毁时释放长时任务；VPN 扩展意外被杀时保留长时任务**，保住 UI 进程以便在后台驱动自动恢复。
4. **指数退避自动恢复与状态竞态防护（`lib/core/ohos/recovery.dart`）**
   - 当鉴权控制通道意外断开（且处于运行态、非用户主动停止、非安全模式）时，立即断开失效连接并按 **2s → 4s → 8s → 16s → 32s（最多 5 次）** 指数退避自动重启恢复；恢复成功或用户停止时立即取消重试。
   - VPN 状态轮询丢弃跨转换的过期结果，不把恢复中的会话误判为停止，也不死等已死扩展写入状态文件。
5. **普通签名下的应用分流发现与诊断日志**
   - 无法使用 `GET_BUNDLE_INFO_PRIVILEGED` 枚举全量应用时，在 `ohos/entry/src/main/module.json5` 声明常用应用 `querySchemes`（上限 50，当前 43 个），于 `ohos/entry/src/main/ets/plugins/InstalledApps.ets` 通过 `bundleManager.canOpenLink()` 探测内置常用应用清单并提供 `getChinaPackageNames()` 支持智能选择；`AccessView` 在鸿蒙端自动合成已保存/导入但未出现在列表中的包名，映射至 `VpnConfig.allowedApplications` / `blockedApplications`。
   - 落盘结构化 `DiagnosticLog`，记录 `vpn_memory_pressure`、`core_failed`、`core_returned`、长时任务取消原因等关键事件以便排查后台被杀问题。

### 3.3 Flutter for HarmonyOS 零侵入上游打包与版本对齐

- 全部新增代码隔离在 `ohos/`、`lib/core/ohos/` 与独立打包脚本 `tool/build_ohos.ps1`；鸿蒙专用插件与 SQLite 覆盖仅在构建阶段瞬时注入并在结束时还原，确保上游 `pubspec.yaml` 保持 **0 改动**。
- **版本已对齐**：`CPF-Flutter/flutter_flutter` 已发布 **`3.50.0+ohos-0.0.1-pre`**（`oh-3.50.0-preview`），基于 Flutter `3.50.0`，直接满足上游 FlClash `pubspec.yaml` 的 `flutter: '>=3.50.0'` 约束。相比 `Ive4/FlClashX` 原先的 `3.47.7+ohos` 参考基线，无需为旧引擎降级主仓库代码，也不再需要 `ScrollCacheExtent` 等 API 兼容层，仅保留构建脚本中的瞬时鸿蒙插件与 SQLite 覆盖。
- **实测编译发现（`3.50.0+ohos-0.0.1-pre`）**：`flutter pub get` 与 `flutter analyze --no-fatal-infos` 均已通过（零错误零警告）；但在该 SDK 下编译测试时，`TargetPlatform.ohos` 穷举 `switch` 缺失集中在外部依赖与子模块：`cupertino_ui`（11 个文件）、`material_ui`（37 个文件）及 `plugins/prism_ui/lib/`（5 个文件：`scroll_behavior.dart`、`side_sheet.dart`、`text_selection_controls.dart`、`theme_data.dart`、`tooltip.dart`），主仓库本次新增与修改的 `lib/` 代码为 0 处。M4 阶段需在鸿蒙打包时通过上游升级或隔离覆盖 / 补丁补齐这些 `TargetPlatform.ohos` 分支。

## 4. M1 & M2 独立模块 vs 上游挂载点清单

> 生成代码（`lib/models/generated/*`、`lib/providers/generated/*`、`lib/database/generated/*`、`lib/l10n/*`）均由工具生成，不在此人工清单中重复列举。

### 4.1 M1：桌面版应用代理

| 独立新增文件 / 目录 | 职责 |
| --- | --- |
| `lib/models/app_proxy.dart` | 应用代理模式、作用域、规则、自定义子规则与目标引用模型 |
| `lib/common/app_proxy/app_proxy_compiler.dart` | 将应用规则编译为内核分流规则 |
| `lib/common/app_proxy/app_proxy_fingerprint.dart` | 计算规则与外部依赖配置指纹 |
| `lib/common/app_proxy/app_proxy_path.dart` | 应用路径规范化与版本化目录 / WindowsApps 匹配辅助 |
| `lib/common/app_proxy/desktop_smart_select.dart` | 桌面端应用代理智能选择分类与匹配规则（系统 / 国内 / 海外 / 未知） |
| `lib/common/app_proxy/multi_subscription.dart` | 跨订阅节点 / 策略组 / 整条订阅解析与配置动态合成 |
| `lib/common/app_proxy/running_processes.dart` | 读取运行中桌面进程用于快速添加规则 |
| `lib/providers/state/app_proxy.dart` | 应用代理设置、跨订阅目标目录与缺失目标校验状态（`part` 文件） |
| `lib/providers/actions/app_proxy.dart` | 应用代理规则保存、启停与重编译动作（`part` 文件） |
| `lib/views/app_proxy/app_proxy_view.dart` | 应用代理主入口与规则管理页 |
| `lib/views/app_proxy/app_proxy_rule_sheet.dart` | 新增 / 编辑规则与自定义子规则表单 |
| `lib/views/app_proxy/app_proxy_pickers.dart` | 运行中进程、已安装应用、连接记录与可执行文件选择器 |
| `lib/views/app_proxy/app_proxy_target_picker.dart` | 跨订阅节点 / 策略组 / 整条订阅目标选择器 |
| `test/common/app_proxy_compiler_test.dart` | 编译与匹配规则回归测试 |
| `test/common/app_proxy_compose_test.dart` | 跨订阅动态合成配置回归测试 |
| `test/common/app_proxy_multisub_test.dart` | 多订阅 / UDP 守卫 / 过滤器 / 子规则 / 锚点与路径规范化回归测试 |
| `test/providers/app_proxy_test.dart` | 应用代理状态与动作测试 |
| `test/views/app_proxy_view_test.dart` | 应用代理视图与交互测试 |
| `test/views/app_proxy_smart_select_test.dart` | 桌面端应用代理智能选择交互测试 |
| `test/common/desktop_smart_select_test.dart` | 桌面端应用分类与智能选择规则测试 |
| `test/views/access_ohos_test.dart` | 鸿蒙访问控制缺失包名合成渲染与计数测试 |

| 上游挂载文件 | 挂载内容 |
| --- | --- |
| `lib/models/models.dart` | 导出 `app_proxy.dart` |
| `lib/models/config.dart` | `Config` 末尾追加 `@Default(defaultAppProxyProps) AppProxyProps appProxyProps` |
| `lib/providers/state.dart` | 注册 `part 'state/app_proxy.dart';` 及最小必要 import |
| `lib/providers/action.dart` | 注册 `part 'actions/app_proxy.dart';` |
| `lib/providers/config.dart` | 接线 `appProxyProps` 配置读写 |
| `lib/providers/state/system.dart` | `configInputs` 透传 `appProxy` |
| `lib/providers/state/profile.dart` | 订阅切换 / 指纹相关最小接线 |
| `lib/providers/state/proxies.dart` | 代理状态与应用代理合成配置衔接 |
| `lib/providers/actions/profiles.dart` | 订阅更新/变更后衔接应用代理检查 |
| `lib/providers/actions/setup_profile.dart` | 配置应用前调用 `multi_subscription` / 编译器动态合成应用代理配置 |
| `lib/providers/actions/backup.dart` | 备份与恢复兼容 `appProxyProps` |
| `lib/views/tools.dart` | 工具页按 `system.isDesktop` 挂载 `const AppProxyEntry()`，手机端仅保留访问控制 |
| `lib/views/navigation.dart` | `Navigation.getItems` 按 `isDesktop ?? system.isDesktop` 仅在桌面端挂载应用代理入口 |
| `lib/views/access.dart` | 鸿蒙端自动合成已保存或剪贴板导入的缺失包名条目 |

### 4.2 M1：关闭窗口释放内存

| 独立新增文件 | 职责 |
| --- | --- |
| `lib/common/memory_reclaim.dart` | 定义 `DesktopMemoryReclaimer` 接口与平台实现（Windows 缩零/恢复 `FLUTTERVIEW`、堆优化与工作集回收；macOS `malloc_zone_pressure_relief`；Linux `malloc_trim`） |
| `test/manager/window_release_test.dart` | 释放/恢复生命周期、表面缩零及托盘菜单一致性回归测试 |

| 上游挂载文件 | 挂载内容 |
| --- | --- |
| `lib/models/config.dart` | `AppSettingProps` 末尾追加 `@Default(true) bool releaseMemoryOnClose` |
| `lib/common/app_ports.dart` | `WindowPort` 增加 `releaseSurface()` / `restoreSurface()` 接口 |
| `lib/common/window.dart` | 实现释放/恢复表面并调用 `desktopMemoryReclaimer`，释放态跳过常规几何保存 |
| `lib/widgets/icon.dart` | 暴露 `clearTargetIconCaches()` 清空已解码与远端图标缓存 |
| `lib/providers/app.dart` | 窗口释放态状态位接线 |
| `lib/providers/actions/system.dart` | 协调释放 / 恢复窗口与清理缓存、回收内存 |
| `lib/providers/actions/theme.dart` / `lib/providers/state/theme.dart` | 释放态下关闭 DWM Blur，恢复时按需重建 |
| `lib/manager/app_manager.dart` | 释放态卸载主 UI 树并保持后台服务与托盘存活 |
| `lib/manager/window_manager.dart` | 关闭窗口时按设置触发隐藏并释放内存 |
| `lib/manager/tray_manager.dart` | 托盘点击唤起主窗口前调用 `restoreWindow()` |
| `lib/pages/home.dart` | 主页面生命周期最小接线 |
| `lib/views/config/general.dart` | 桌面端通用设置页挂载 `releaseMemoryOnClose` 开关 |
| `test/manager/window_manager_test.dart` / `test/providers/system_action_test.dart` | 适配新增 `WindowPort` 接口与释放动作回归 |

### 4.3 M2：类 ClashX 全桌面端强托盘菜单

| 独立新增文件 | 职责 |
| --- | --- |
| `lib/models/tray_extras.dart` | 不可变 `TrayProfileSummary` 与 `TrayExtras` 数据结构（仅依赖 `collection`、`foundation` 与 `app_proxy.dart`） |
| `lib/providers/state/tray_extras.dart` | `trayExtras` provider 聚合订阅列表、当前订阅、应用代理模式/启用规则数与 `allowLan`（`part of '../state.dart';`） |
| `lib/common/tray_extras.dart` | 构造订阅、应用代理与运行时扩展菜单（`part of 'tray.dart';`，零独立 `import` 以满足 `layer_direction_test` 与 `platform_layering_test`） |
| `test/common/tray_clashx_test.dart` | 覆盖 Windows / Linux / macOS 的策略组延迟、订阅切换/更新、应用代理快切与运行时操作测试 |

| 上游挂载文件 | 挂载内容 |
| --- | --- |
| `lib/models/state.dart` | 导入并导出 `tray_extras.dart`，并在 `TrayState` 末尾追加 `@Default(TrayExtras()) TrayExtras extras` |
| `lib/providers/state.dart` | 注册 `part 'state/tray_extras.dart';` |
| `lib/providers/state/system.dart` | `trayState` 透传 `extras: ref.watch(trayExtrasProvider)` |
| `lib/providers/actions/system.dart` | 新增薄托盘动作方法（`updateAllowLan`、`closeAllConnections`、`restartCore`、`selectProfile`、`updateProfileById`、`updateAllProfiles`、`setAppProxyMode`） |
| `lib/common/tray.dart` | 注册 `part 'tray_extras.dart';`、`listsGroups => true`，挂载订阅、应用代理与运行时扩展菜单片段 |
| `test/common/tray_menu_test.dart` | 更新非 macOS 用例断言（桌面端统一输出策略组与测速，同时保持 Windows/Linux 无 macOS 专属图标/网速标题） |
| `test/manager/window_release_test.dart` | 补充含订阅、应用代理与 Allow LAN 的托盘菜单释放前后一致性校验 |

### 4.4 本地化文件（M1 & M2 共用）

- `arb/intl_en.arb`、`arb/intl_zh.arb`、`arb/intl_ja.arb`、`arb/intl_ru.arb`、`arb/intl_fr.arb`、`arb/intl_es.arb`、`arb/intl_ko.arb`：末尾集中追加 `appProxy*`、`releaseMemoryOnClose`、`updateAllProfiles` 等词条；运行 `flutter gen-l10n` 自动更新 `lib/l10n/`。
