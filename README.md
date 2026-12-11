# HaiLanConnect — Paper 1.21 远程管理插件 & FlClash 液态玻璃 Android 客户端

一套面向 Minecraft Java **Paper 1.21.x**（兼容 Purpur / Leaves）的远程运维方案，由服务端桥接插件 **HaiLanConnect** 与 **Flutter Material Design 3（FlClash Liquid Glass 液态玻璃视觉风格）Android App** 组成。

## 功能亮点

### 1. Paper 1.21 插件 (`plugin/`)
- **VPS 与服务端深度监控**：读取 Linux `/proc` 实时采集宿主机 **CPU 负载 / 核心数 / Load Average**、**物理内存 & Swap**、**VPS 宿主机运行时间**，并同步监控 **MC 开服运行时长**、**JVM 堆内存**、**TPS (1m/5m/15m)**、**MSPT**、在线人数、加载区块与实体数。
- **负载与活跃热力图采集（支持重启持久化）**：离线状态下也持续轻量采样近 60 次实时负载矩阵与 `7日 × 12时段` 周活跃热力图，并自动原子落盘至 `plugins/HaiLanConnect/heatmap-cache.json`，服务器重启不丢周活跃记录。
- **经济管理（纯 Vault 对接）**：直接对接 **Vault API**（自动兼容 EssentialsX、XConomy、CMI 等主流经济插件，不内置多余经济引擎），支持余额查询、财富排行与增加/扣除/设定余额。
- **LuckPerms 权限组管理**：完整对接 **LuckPerms v5 API**，支持查看/创建/删除权限组、修改权重与前后缀、管理组继承与权限节点、切换玩家主组、添加/移除永久或限时权限组。
- **玩家管理**：在线玩家实时卡片与离线玩家查询，支持踢出、永久/限时封禁、解封、游戏模式切换、回血饱食、传送、OP 管理、私信与全服公告。
- **实时控制台**：挂接 Log4j2 实时流式推送日志，保留历史环形缓冲，支持远程在主线程安全执行控制台指令。
- **安全与单端口设计**：内嵌 Netty 单端口同时承载 HTTP REST API + WebSocket (`/ws`)，首次启动自动生成 32 位高强度随机认证密钥并仅写入 `plugins/HaiLanConnect/config.yml`（**绝对不会输出到控制台或聊天栏**，控制台流自动脱敏），支持 IP 白名单、防暴力破解限流与审计日志。

### 2. Android 客户端 (`android-app/`)
- **FlClash 液态玻璃 & OriginOS 原子动效**：
  - 自研单次离屏降采样图集引擎（`HaiLanGlassHost`）与严格槽位钳位 GLSL 折射着色器（`shaders/hailan_glass.frag`），零 `BackdropFilter` 渲染通道打断，高刷旗舰稳跑满帧。
  - 真实弹簧物理（`SpringSimulation`）驱动的原子空间页面切换、交错弹性卡片入场、平滑滚动数字、指尖按压光晕涟漪与悬浮弹簧底栏/浮层；顶部原子胶囊通知（`FlToast`）支持上滑关闭且绝不遮挡底部导航栏。
  - 无边框四阶浅灰/纸白与暗色阶梯表面、连续超椭圆圆角卡片、高斯平滑实时曲线与交互式 **负载热力图卡片**（支持「7日活跃」与「实时负载」双视图切换及点击查看时段详情）。
- **内置可交互演示模式（Demo Mode）**：无需先部署服务端即可在首页或配置页一键体验完整的实时曲线、热力图、经济/权限编辑与控制台指令响应。
- **极简多服务器连接**：仅需填写 **服务器地址 + 端口号 + 认证密钥 (Token)** 即可一键连接并管理多台 Paper 服务器。

---

## 目录结构

```text
HaiLanConnect/
├── .github/workflows/build.yml   # GitHub Actions 自动编译插件 JAR、连接预览图与 Android APK
├── docs/API_PROTOCOL.md          # HTTP REST + WebSocket 协议文档
├── plugin/                       # Paper 1.21.x (Java 21) Gradle 插件项目
└── android-app/                  # Flutter (Material 3 · Liquid Glass) Android 客户端项目
```

---

## 在 GitHub 上一键编译

推送代码到 `main` 分支后，GitHub Actions 工作流 `Build HaiLanConnect (Paper Plugin & Android APK)` 会自动构建并上传以下产物（**Artifacts**）：
1. `HaiLanConnect-Paper-1.21-JAR` -> `HaiLanConnect-1.3.0.jar`
2. `HaiLanConnect-Android-APK` -> `HaiLanConnect-Android-release.apk`
3. `HaiLanConnect-Connected-Previews` -> 多视角真机比例连接效果图 PNG

> 推送版本标签（如 `git tag v1.3.0 && git push origin v1.3.0`）还会自动创建 GitHub Release 并附带插件 JAR 与 Android APK。

---

## 服务端部署与配对步骤

1. 将编译好的 `HaiLanConnect-1.3.0.jar` 放入 Paper 1.21.x 服务端的 `plugins/` 目录。
2. 如需使用经济与权限组管理，请确保服务端已安装 **Vault + 任意经济插件（如 EssentialsX / XConomy / CMI）** 以及 **LuckPerms**。
3. 启动服务端，插件会自动生成 `plugins/HaiLanConnect/config.yml` 并写入 32 位高强度随机认证密钥（`security.token`）。
4. 在 VPS 防火墙 / 安全组放行配置中的桥接端口（默认 TCP `25580`，生产环境推荐配合 Nginx/Caddy 反代并开启 WSS/HTTPS）。
5. **安全提示**：认证密钥**绝对不会**打印到控制台或游戏聊天栏，请直接打开 `plugins/HaiLanConnect/config.yml` 查看或自定义修改（修改后执行 `/hailan reload` 生效）。
6. 打开 Android App，点击 **添加服务器**，填入 **地址、端口号、认证密钥 (Token)** 即可连接！

### 常用服务端指令（权限 `hailanconnect.admin`，默认 OP；兼容别名 `/hlc`、`/hailanconnect`、`/lianjie`）
- `/hailan status` — 查看监听端口、已连接 App 数、Vault & LuckPerms 联动状态
- `/hailan reload` — 重载配置并平滑重启桥接服务
