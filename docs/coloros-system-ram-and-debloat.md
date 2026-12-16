# ColorOS 15 系统精简与开机内存优化指南（仅系统侧，不动内核）

本指南面向 OnePlus Ace 5 Pro（PKR110 / hummer）ColorOS 15，目标是在**不修改、不重编内核，也不更换 `boot.img`** 的前提下，通过精简预装应用、治理后台常驻服务、调整少量系统属性来降低开机后用户态占用的 RAM。

> 适用范围：已解锁 bootloader、能使用 `adb` 的设备；部分系统属性调整需要 root（SukiSU / APatch 等）。
> 风险提示：系统精简涉及修改用户数据和系统设置，操作前请确认能通过 fastboot / 官方全量包恢复；**不要删除系统分区 APK**，优先使用可恢复的“按用户卸载”。

---

## 1. 先建立基线

所有优化都必须可对比，不要凭感觉判断“变流畅了”。

### 1.1 记录系统版本

```bash
adb shell getprop ro.build.display.id
adb shell getprop ro.build.version.release
adb shell getprop ro.build.version.security_patch
adb shell getprop ro.product.model
```

### 1.2 采集内存与进程基线

```bash
adb shell free -m
adb shell cat /proc/meminfo
adb shell dumpsys meminfo -s > meminfo-before.txt
adb shell ps -A -o PID,USER,RSS,NAME --sort=-RSS | head -40
```

有 root 时补充：

```bash
adb shell su -c 'dumpsys meminfo -s' > meminfo-root-before.txt
adb shell su -c 'ps -A -o PID,USER,RSS,NAME --sort=-RSS | head -40'
```

重点观察：

- `MemTotal` / `MemAvailable`：可用内存比单看 `MemFree` 更有意义；
- `Slab`、`KernelStack`、`PageTables`：判断系统侧还是内核侧占用；
- `dumpsys meminfo -s` 中各进程的 PSS / RSS；
- top 进程里是否有 ColorOS 预装应用、云服务、应用商店、浏览器等常驻。

### 1.3 采集应用包列表

```bash
adb shell pm list packages -s -u --user 0 > packages-system.txt
adb shell pm list packages -3 > packages-user.txt
adb shell pm list packages -d > packages-disabled.txt
adb shell dumpsys package > dumpsys-package.txt
```

有 root 时补充各分区的应用目录（只读查看，不要修改）：

```bash
adb shell su -c 'ls -R /system/app /system/priv-app /product/app /product/priv-app /my_product/app /my_product/priv-app 2>/dev/null' > app-dirs.txt
```

---

## 2. 精简预装应用（收益最大、最安全）

### 2.1 风险分级

不要按“名字像不像系统应用”判断，按风险和依赖判断：

| 风险等级 | 判断依据 | 典型类别 |
|---|---|---|
| 一般可卸载 | 纯增值应用，不参与系统启动，无默认角色，无核心服务依赖 | 应用市场、浏览器、视频、音乐、社区、商城、游戏中心、用户手册、反馈、云服务等 |
| 谨慎处理 | 卸载会影响默认功能或账号/推送/同步，但通常可由替代品接管 | 桌面/Launcher、输入法、相册、相机、文件管理、软件商店、账号服务、推送服务、系统更新 |
| 不要卸载 | 系统框架、SystemUI、Settings、权限管理、电话/短信、网络栈、vold、SELinux、OTA、安全组件 | 卸载会导致功能缺失、卡开机或无法恢复 |
| 成组组件 | 同一功能由多个 APK / 服务 / overlay 组成，只删一个会残留或崩溃 | 主题、壁纸、悬浮窗、侧边栏、跨屏互联、多用户/应用分身 |

**注意：** ColorOS 版本、地区、机型不同，包名会有差异；网上的“一键精简列表”不能直接照搬。必须结合本机 `dumpsys package`、安装分区和实际使用情况判断。

### 2.2 推荐操作：按用户卸载（可恢复）

```bash
# 对当前用户卸载，保留系统分区 APK
adb shell pm uninstall -k --user 0 <包名>

# 恢复
adb shell cmd package install-existing <包名>
```

说明：

- `pm uninstall -k --user 0` 只对当前用户卸载，系统分区文件还在，通常可以通过 `cmd package install-existing` 恢复；
- 不要用 root 直接 `rm -rf` 删除 `/system`、`/product`、`/my_product` 下的 APK；
- 不建议一开始就用 `pm disable-user` 冻结系统核心包；冻结核心组件同样可能导致权限弹窗异常、无法设置默认应用、OTA 失败甚至卡开机；
- 每卸载一个或一批应用后，重启并验证功能（桌面、相机、相册、电话、短信、网络、输入法、通知、支付/银行类 App）。

### 2.3 检查是否真的不再常驻

```bash
adb shell dumpsys meminfo -s | grep -i <包名关键词>
adb shell ps -A | grep -i <包名关键词>
```

如果进程仍在运行，可能是被其他系统服务拉起，或者存在关联启动，需要继续检查自启动和关联启动设置。

### 2.4 建议顺序

1. 先处理纯增值预装应用（浏览器、视频、音乐、社区、商城、游戏中心、用户手册、反馈等）；
2. 重启并对比 `MemAvailable`；
3. 再处理半核心组件（云服务、推送、账号、软件商店等），逐个验证；
4. 最后才考虑桌面、输入法、相机/相册等默认功能应用是否替换。

---

## 3. 切断自启与后台常驻

很多内存不是 APK 体积造成的，而是后台进程、关联启动和常驻服务造成的。

### 3.1 ColorOS 设置项

- 设置 → 应用 → 自启动管理：只保留微信、支付宝、输入法、桌面等必须项；
- 设置 → 应用 → 关联启动：关闭不常用应用的关联启动；
- 设置 → 电池 → 应用耗电管理：对不常用应用设置为“限制后台”；
- 关闭不用的系统功能：负一屏、跨屏互联、多用户/应用分身、打印服务、无障碍服务、设备互联等；
- 系统更新、软件商店等可以按需限制后台，但不要卸载到影响 OTA 或基础服务。

### 3.2 避免的做法

- 不要安装“内存清理 / 加速 / 省电大师”类 App，它们本身会常驻并制造进程抖动；
- 不要盲目修改 LMK / OOM 参数或频繁强杀后台，可能导致应用频繁重启、耗电增加；
- 不要用来源不明的“一键精简脚本”直接删除系统分区内容。

---

## 4. 系统属性与常驻服务调整（需要 root）

以下属于进阶项，收益通常小于应用精简，且可能影响调试、流畅度或多任务；**每改一项都要单独重启并对比测试，保留恢复方式**。

### 4.1 缩小日志缓冲区（低风险）

减少 logd 占用：

```text
persist.logd.size
```

可用 root 属性工具（如 Magisk / KernelSU / APatch 的 resetprop 模块）设置较小的日志缓冲大小。代价是日志保留变少，排查问题时可能需要临时恢复。

### 4.2 关闭系统追踪（按需）

不需要 Perfetto / 系统 trace 调试时，可考虑：

```text
persist.traced.enable=0
```

会减少相关常驻开销，但会影响性能抓取/调试工具使用。

### 4.3 低内存模式（实验性，谨慎）

```text
ro.config.low_ram=true
```

低内存模式会让 Android 的内存策略更激进、减少部分缓存和资源占用，能降低内存占用，但可能影响多任务、动画和部分应用行为；需要在 root 模块或对应系统属性覆盖方式中测试，并确认可以恢复。**不建议在主力机上未经测试直接长期使用。**

### 4.4 zram / 内存拓展（不要盲关）

ColorOS 的“内存拓展”本质上是拿存储做 swap/zram，属于用存储和 CPU 换取内存压力缓解：

- 它不一定降低“已用 RAM”，关闭后反而可能增加 OOM 和卡顿；
- 是否关闭应结合 `MemAvailable`、实际卡顿和应用重载情况测试；
- 不要把它当作降低 RAM 占用的主要手段。

---

## 5. 推荐执行流程

1. 采集基线：`free -m`、`/proc/meminfo`、`dumpsys meminfo -s`、`packages-system.txt`；
2. 卸载纯增值预装（`pm uninstall -k --user 0`），重启，对比 `MemAvailable` 与 top 进程；
3. 治理自启动 / 关联启动 / 后台运行，重启再对比；
4. 逐项处理云服务、推送、账号、软件商店等半核心组件，每项验证功能；
5. 最后再尝试 logd / traced / low_ram 属性调整；
6. 保留恢复命令和原厂系统/boot 备份，避免影响后续 OTA。

---

## 6. 常见风险与回滚

- **功能缺失**：卸载了默认桌面、输入法、相册、相机、应用商店等，先恢复对应包：`adb shell cmd package install-existing <包名>`；
- **权限弹窗/默认应用异常**：检查是否禁用了权限控制器、包安装器、SystemUI 或设置相关组件；
- **OTA 失败**：系统应用被删除或系统分区被修改会破坏校验，优先使用按用户卸载而非删系统分区文件；
- **无法开机**：普通 `pm uninstall --user 0` 一般不会导致系统分区损坏，但冻结/删除核心组件可能造成卡开机；需通过 fastboot / 官方全量包恢复；
- **版本混用**：不要混用不同 ColorOS 版本的 boot、system、vendor 精简方案。

---

## 7. 快速命令备忘

```bash
# 查看系统应用
adb shell pm list packages -s -u --user 0

# 卸载 / 恢复（对当前用户）
adb shell pm uninstall -k --user 0 <包名>
adb shell cmd package install-existing <包名>

# 内存基线
adb shell free -m
adb shell cat /proc/meminfo
adb shell dumpsys meminfo -s

# 按 RSS 排序看进程
adb shell ps -A -o PID,USER,RSS,NAME --sort=-RSS | head -40
```

---

## 8. 说明

- 本指南**不修改内核、不重编 `boot.img`**，所有改动都在系统/应用/系统属性层；
- 内核侧优化（关闭调试配置、精简驱动等）请参考项目主 README 和内核构建配置，与本指南互不依赖；
- 如需按本机实际包名生成“可安全卸载 / 谨慎 / 不能动”清单，请提供 `adb shell pm list packages -s -u --user 0` 的输出。
