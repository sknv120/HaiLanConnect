# LianJie — Paper 1.21 远程管理插件 & FlClash 风格 Android 客户端

一套面向 Minecraft Java **Paper 1.21.x**（兼容 Purpur / Leaves）的远程运维方案，由服务端桥接插件 **LianJieBridge** 与 **Flutter Material Design 3（FlClash 视觉风格）Android App** 组成。

## 功能亮点

### 1. Paper 1.21 插件 (`plugin/`)
- **VPS 与服务端深度监控**：读取 Linux `/proc` 实时采集宿主机 **CPU 负载 / 核心数 / Load Average**、**物理内存 & Swap**、**VPS 宿主机运行时间**，并同步监控 **MC 开服运行时长**、**JVM 堆内存**、**TPS (1m/5m/15m)**、**MSPT**、在线人数、加载区块与实体数。
- **经济管理（纯 Vault 对接）**：直接对接 **Vault API**（自动兼容 EssentialsX、XConomy、CMI 等主流经济插件，不内置多余经济引擎），支持余额查询、财富排行与增加/扣除/设定余额。
- **LuckPerms 权限组管理**：完整对接 **LuckPerms v5 API**，支持查看/创建/删除权限组、修改权重与前后缀、管理组继承与权限节点、切换玩家主组、添加/移除永久或限时权限组。
- **玩家管理**：在线玩家实时卡片与离线玩家查询，支持踢出、永久/限时封禁、解封、游戏模式切换、回血饱食、传送、OP 管理、私信与全服公告。
- **实时控制台**：挂接 Log4j2 实时流式推送日志，保留历史环形缓冲，支持远程在主线程安全执行控制台指令。
- **安全与单端口设计**：内嵌 Netty 单端口同时承载 HTTP REST API + WebSocket (`/ws`)，首次启动自动生成 32 位随机 Token，支持 IP 白名单、审计日志与 `/lianjie uri` 一键导入链接。

### 2. Android 客户端 (`android-app/`)
- **FlClash 风格 Material Design 3 UI**：支持 Android 12+ Material You 动态取色、6 套预设强调色、亮色/暗色/纯黑 AMOLED 模式、微边框圆角卡片、自绘平滑贝塞尔曲线面积图、响应式底部导航栏 / 平板侧边栏、仪表盘一键连接悬浮按钮（FAB）。
- **多服务器节点管理**：像 FlClash 切换配置一样自由管理多台 Minecraft 服务器，支持复制/粘贴 `lianjie://connect?...` 链接一键导入。

---

## 目录结构

```text
lianjiedev/
├── .github/workflows/build.yml   # GitHub Actions 自动编译插件 JAR 与 Android APK
├── docs/API_PROTOCOL.md          # HTTP REST + WebSocket 协议文档
├── plugin/                       # Paper 1.21.x (Java 21) Gradle 插件项目
└── android-app/                  # Flutter (Material 3) Android 客户端项目
```

---

## 在 GitHub 上一键编译

将整个 `lianjiedev` 目录推送到你的 GitHub 仓库（`main` 或 `master` 分支）：

```bash
cd /storage/emulated/0/lianjiedev
git init
git add .
git commit -m "Initial commit: LianJie Paper plugin and Flutter Android app"
git branch -M main
git remote add origin https://github.com/<你的用户名>/<你的仓库名>.git
git push -u origin main
```

推送后，进入仓库 **Actions** 页面即可看到自动运行的工作流 `Build LianJie (Paper Plugin & Android APK)`，完成后在 **Artifacts** 区域下载：
1. `LianJieBridge-Paper-1.21-JAR` -> `LianJieBridge-1.0.0.jar`
2. `LianJie-Android-APK` -> `LianJie-Android-release.apk`

> 如果推送版本标签（例如 `git tag v1.0.0 && git push origin v1.0.0`），工作流还会自动创建 GitHub Release 并附带两个编译产物。

---

## 服务端部署与配对步骤

1. 将编译好的 `LianJieBridge-1.0.0.jar` 放入 Paper 1.21.x 服务端的 `plugins/` 目录。
2. 如需使用经济与权限组管理，请确保服务端已安装 **Vault + 任意经济插件（如 EssentialsX / XConomy / CMI）** 以及 **LuckPerms**。
3. 启动服务端，插件会自动生成 `plugins/LianJieBridge/config.yml` 及 32 位高强度随机 Token。
4. 在 VPS 防火墙 / 安全组放行配置中的桥接端口（默认 TCP `25580`，生产环境推荐配合 Nginx/Caddy 反代并开启 WSS/HTTPS）。
5. 可在 `config.yml` 中填写 `server.public-host` 为你的 VPS 公网 IP 或域名后执行 `/lianjie reload`。
6. 在控制台输入 `/lianjie uri`，复制生成的 `lianjie://connect?...` 链接，在 Android App 的 **配置 -> 导入链接** 中粘贴即可自动连接！

### 常用服务端指令（权限 `lianjie.admin`，默认 OP）
- `/lianjie status` — 查看监听端口、已连接 App 数、Vault & LuckPerms 联动状态
- `/lianjie token` — 查看当前安全访问 Token
- `/lianjie uri` — 生成 App 一键导入链接
- `/lianjie reload` — 重载配置并平滑重启桥接服务
