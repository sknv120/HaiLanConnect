# HaiLanConnect API 与 WebSocket 通信协议文档

## 1. 鉴权与基础规范

- **监听方式**：插件内嵌单端口 Netty 服务（默认 `0.0.0.0:25580`），同时承载 HTTP REST API 与 WebSocket (`/ws`)。
- **鉴权方式**（除 `/api/ping` 外全部需要）：
  - HTTP 请求头：`Authorization: Bearer <token>` 或 `X-Api-Key: <token>`
  - WebSocket 握手：`ws://<host>:<port>/ws?token=<token>` 或在升级请求头中携带 `Authorization: Bearer <token>`
- **统一响应封装**：
  ```json
  {
    "ok": true,
    "code": 200,
    "message": "OK",
    "data": {}
  }
  ```

---

## 2. HTTP REST 接口清单

### 2.1 状态、VPS 监控与热力图
| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/ping` | 无需鉴权的存活探测，返回插件名称（`HaiLanConnect`）、版本与服务器名称 |
| `GET` | `/api/v1/overview` | 完整概览：Paper 指标（TPS 1m/5m/15m、MSPT、在线人数、世界/区块/实体、开服运行时长）、VPS 宿主机指标（系统 CPU%、MC 进程 CPU%、核心数、Load Avg、物理内存、Swap、VPS 宿主机运行时长）、JVM 堆内存与线程数、Vault & LuckPerms 联动状态，以及 `heatmap`（`recent` 近 60 次实时负载矩阵 + `weekly` 7×12 两小时粒度周活跃热力图） |

### 2.2 玩家管理
| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/v1/players` | 获取全部在线玩家详细信息（血量/饱食/延迟/坐标/游戏模式/IP/OP/Vault余额/LuckPerms主组与前后缀）以及当前封禁列表 |
| `GET` | `/api/v1/players/lookup?query=<nameOrUuid>` | 查询指定在线或离线玩家详情（含余额、OP、封禁态与 LuckPerms 详情） |
| `POST` | `/api/v1/players/action` | 执行玩家管理动作 |

`POST /api/v1/players/action` 请求体：
```json
{
  "target": "Steve",
  "action": "kick | ban | unban | gamemode | heal | feed | op | deop | msg | tp | broadcast",
  "reason": "可选原因（kick/ban）",
  "value": "模式名 / 私信内容 / 公告内容 / 传送目标玩家或 world,x,y,z",
  "durationMinutes": 0
}
```

### 2.3 经济管理（纯 Vault 对接）
> 插件本身不注册也不内置任何经济实现，直接通过 Vault API 对接 EssentialsX、XConomy、CMI 等第三方经济插件。未检测到 Vault 经济插件时返回 `HTTP 503`。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/v1/economy/status` | 查询 Vault 经济接入状态与当前经济插件名称 |
| `GET` | `/api/v1/economy/top?limit=30` | 获取玩家财富排行榜 |
| `GET` | `/api/v1/economy/balance?player=<nameOrUuid>` | 查询指定玩家余额 |
| `POST` | `/api/v1/economy/modify` | 修改余额：`{"player": "Steve", "operation": "add|remove|set", "amount": 1000}` |

### 2.4 LuckPerms 权限组管理
| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/v1/luckperms/groups` | 列出所有权限组（按权重降序，含前后缀、父级继承与权限节点列表） |
| `POST` | `/api/v1/luckperms/groups/create` | 创建权限组：`{"name": "vip", "weight": 10}` |
| `POST` | `/api/v1/luckperms/groups/delete` | 删除权限组：`{"name": "vip"}`（禁止删除 `default`） |
| `POST` | `/api/v1/luckperms/groups/modify` | 编辑权限组（`add_perm`, `remove_perm`, `set_prefix`, `set_suffix`, `set_weight`, `add_parent`, `remove_parent`） |
| `GET` | `/api/v1/luckperms/user?player=<nameOrUuid>` | 查询玩家主权限组、所有继承组（含临时过期时间戳）、独立权限节点与前后缀 |
| `POST` | `/api/v1/luckperms/user/modify` | 编辑玩家权限（`set_primary_group`, `add_group`, `remove_group`, `add_perm`, `remove_perm`, `set_prefix`, `set_suffix`, `clear_prefix`, `clear_suffix`，支持 `durationSeconds` 临时期限） |

### 2.5 控制台
| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/api/v1/console/history?limit=200` | 拉取最近环形缓冲日志 |
| `POST` | `/api/v1/console/command` | 在主线程安全执行控制台指令：`{"command": "say hello"}` |

---

## 3. WebSocket 实时事件 (`/ws`)

服务端推送信封：`{"type": "<event>", "data": ...}`

- `hello`：握手成功后立即下发 `{ pluginVersion, overview, history }`
- `metrics`：按 `push-interval-seconds`（默认 2 秒）周期推送最新 `overview`（含 `heatmap`）
- `console_log`：Log4j2 实时捕获的单条日志 `{ id, timestampMs, level, logger, thread, message }`
- `players_changed`：玩家加入/退出时实时通知 `{ event: "join"|"quit", player, onlineCount, timestampMs }`
- `pong`：心跳响应

客户端上行消息：
- `{"type": "ping"}`
- `{"type": "command", "command": "tps"}`
