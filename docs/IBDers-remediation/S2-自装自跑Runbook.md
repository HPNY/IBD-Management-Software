# S2-自装自跑 Runbook（Docker Desktop + WSL2，用户自行安装与执行）

> 状态：**准备稿，未由 agent 执行**。用户已裁定「Docker Desktop + WSL2 由用户自装自跑」，S2-1..S2-4 在任务树中维持 **blocked**，阻塞备注已改为「用户自装自跑」。本文件只提供安装顺序、验收步骤与记录表；不代替执行，不代表任何一项已通过。

## 0. 适用范围与边界

- 对应总册收尾任务的 S2-1..S2-4 / E1–E4：compose 健康、解析原件 24h 清理、Web 真实 PDF→趋势、医生端授权与审计闭环。
- 本机**没有 Docker 环境**；agent 未运行 `docker compose`、未启动任何容器、未上传真实 PDF。以下命令全部由用户在 PowerShell 中自行执行。
- 当前 PoP 开关保持默认关闭：`REQUIRE_POP=false`、`REQUIRE_POP_AUDIT=false`、`POP_REPLAY_STORE=memory`。S2 验收不需要也不得改成 `true`。
- 自装自跑使用真实密钥（至少是本地随机强值），不要直接沿用 `.env.example` 的占位密码，也不要把 `.env` 提交到 git。
- 遇阻就停：记录命令、原始输出、`docker compose ps`、相关 `logs`，然后回到任务树上报，不要为了「看起来通过」跳过失败或改写验收结论。

## 1. 用户自装：WSL2 + Docker Desktop（可由用户自己完成，不需要 agent 操作）

### 1.1 前置检查（PowerShell，建议管理员）

```powershell
wsl --status
wsl --list --verbose
```

- Windows 10 2004（build 19041+）或 Windows 11，建议开启 CPU 虚拟化（任务管理器 → 性能 → CPU → 虚拟化：已启用）。若未启用，重启进 BIOS/UEFI 开启 Intel VT-x 或 AMD-V。
- 安装 WSL2 发行版（如 Ubuntu）通常需要管理员权限：

```powershell
wsl --install -d Ubuntu
wsl --set-default-version 2
wsl --update
wsl --list --verbose
```

- 按提示重启、首次进入 Ubuntu 设置 Linux 用户名/密码；确认 `wsl -l -v` 中 Ubuntu 的 VERSION 为 **2**。若发行版只在 WSL1，可执行 `wsl --set-version Ubuntu 2`。

### 1.2 安装 Docker Desktop

1. 下载 Docker Desktop for Windows（x86_64；ARM 设备选 ARM 版）并运行安装程序。
2. 安装时勾选 **Use WSL 2 instead of Hyper-V**（若提示）；完成后重启（或注销后重新登录）。
3. 启动 Docker Desktop，完成首次引导；Settings → General 勾选 **Use the WSL 2 based engine**；Settings → Resources → WSL Integration 开启 Ubuntu。
4. 验证（PowerShell）：

```powershell
docker version
docker compose version
docker run --rm hello-world
```

- 若 `docker` 命令找不到或 daemon 未启动：先完全启动 Docker Desktop 并等托盘图标稳定，再重开终端。若企业环境限制 WSL2/虚拟化，记录报错并停在 S2，不强行改用其他方案。

## 2. S2-1：docker compose 配置与健康检查

以下命令均在仓库根目录执行：

```powershell
Set-Location "C:\Users\huangmingyu\Desktop\IBD Management Software"
Copy-Item .env.example .env -ErrorAction SilentlyContinue  # 已有 .env 则手工检查，勿覆盖现有密钥
```

### 2.1 填写 `.env`（本地开发，一次性）

`.env.example` 缺少 `NODE_ENV`、`JWT_SECRET`，且 `PARSE_WORKER_TOKEN` 为空；compose 会因必填变量为空直接拒绝启动。用编辑器打开 `.env`，至少设置：

```dotenv
NODE_ENV=development
POSTGRES_USER=ibd
POSTGRES_DB=ibd
POSTGRES_PASSWORD=<本机随机强密码>
MINIO_ROOT_USER=<本机 MinIO 用户名，不用默认占位>
MINIO_ROOT_PASSWORD=<本机 MinIO 强密码>
STORAGE_DRIVER=local
STORAGE_SECRET=<本机随机值>
JWT_SECRET=<本机随机值>
PARSE_WORKER_TOKEN=<本机随机值>
REDIS_PASSWORD=<本机随机值>
PUBLIC_BASE_URL=http://localhost:3000
DEV_SMS_CODE=123456
ENABLE_DEV_SMS_LOGIN=true
REQUIRE_POP=false
REQUIRE_POP_AUDIT=false
POP_REPLAY_STORE=memory
```

生成 32 字节十六进制随机串（Node 已在仓库依赖中）：

```powershell
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

注意：
- `.env` 已被 git 忽略；`git status` 不应出现 `.env`。
- 如果要保持默认 24h 保留策略，先保持 `PARSE_SOURCE_SWEEP_ENABLED=true`、`PARSE_SOURCE_SWEEP_INTERVAL_MS=3600000`、`PARSE_SOURCE_RETENTION_HOURS=24`。
- 不要把 `NODE_ENV=production` 与开发验证码/占位值混用；本 Runbook 面向本地开发验证。

### 2.2 校验与启动

```powershell
docker compose config --quiet
if ($LASTEXITCODE -ne 0) { Write-Host "compose config 失败，先修正 .env 必填项" }
docker compose up -d --build
docker compose ps
```

- 首次构建 API 与 parse-worker 镜像需要几分钟；等所有容器稳定。
- 预期：`postgres`、`redis`、`minio` 为 healthy；`api`、`parse-worker` 为 Up。`api` 启动时执行迁移（`RUN_MIGRATIONS` 默认 true）。
- 已知环境细节（代码事实，未在本机验证）：`redis` 的 healthcheck 是 `redis-cli ping`（compose 第 26 行），而 redis 启动了 `--requirepass`；若 `docker compose ps` 显示 redis **unhealthy**（日志含 NOAUTH），这是当前 compose 的健康检查缺陷，不是你的操作错误。请保留 `docker compose ps` / `docker compose logs redis` 证据并停下上报；不要自行修改 compose 后声称 S2-1 按原样通过。

### 2.3 健康与日志

```powershell
Invoke-WebRequest "http://localhost:3000/health" -UseBasicParsing | Select-Object StatusCode, Content
docker compose logs api --tail 100
docker compose logs parse-worker --tail 100
```

- 预期 `/health` 返回 HTTP 200；API 日志无启动崩溃/迁移失败；worker 无启动崩溃。
- API 文档（开发环境）：http://localhost:3000/docs。
- S2-1 通过标准：`docker compose config --quiet` 退出码 0、`docker compose up -d --build` 后全部核心服务 Up/healthy、`/health` 返回 200，且无服务重启崩溃。记录 `docker compose ps` 输出。

## 3. S2-2：解析原件 24h 自动清理（E1）

### 3.1 默认策略观察（不压缩时间）

1. 先按第 4 节上传并解析一份真实报告（解析会产生 parse job）。
2. 检查 job 与原件：

```powershell
docker compose exec postgres psql -U ibd -d ibd -c "SELECT id, status, "sourceDeleted", "retainSource", "updatedAt", "objectKey" FROM parse_jobs ORDER BY "updatedAt" DESC LIMIT 5;"
```

（若 `.env` 改了 `POSTGRES_USER`/`POSTGRES_DB`，替换 `-U` / `-d` 的值。）

3. 主路径说明：Web「批量 PDF 解析」confirm 时传 `deleteSource: true`，成功后会立即删原件并置 `sourceDeleted=true`；`retainSource=true` 的 job 永不删；queued/running 不删。因此若 confirm 主路径已删除，**不能仅凭 `sourceDeleted=true` 证明 sweep 生效**，要观察 sweep 日志或构造一个终态且 `sourceDeleted=false` 的超期 job（见 3.2 加速法）。
4. 默认 24h 观察：等待超过 24h + 一个 sweep 周期（默认 1h），再查询同一 job 并看 API 日志出现 `parse source sweep` 记录。

### 3.2 加速观察（仅本地验证，记录所用值）

1. 在 `.env` 临时设置：

```dotenv
PARSE_SOURCE_SWEEP_ENABLED=true
PARSE_SOURCE_SWEEP_INTERVAL_MS=5000
PARSE_SOURCE_RETENTION_HOURS=0.001
```

（`0.001` 小时约 3.6 秒；代码接受 >0 的随机正数，不限整数。）
2. 重建 API 让新环境变量生效（不改动数据卷）：

```powershell
docker compose up -d --force-recreate api
docker compose logs api --tail 50
```

3. 上传并完成一次解析（或让一个 job 进入终态 `done`/`failed` 且 `sourceDeleted=false`、`retainSource=false`）；等待数秒后检查：

```powershell
docker compose logs api --tail 100 | Select-String "parse source sweep"
docker compose exec postgres psql -U ibd -d ibd -c "SELECT id, status, "sourceDeleted", "retainSource", "updatedAt", "objectKey" FROM parse_jobs ORDER BY "updatedAt" DESC LIMIT 5;"
```

4. 预期：终态且超期的 job 原件被删、`sourceDeleted=true`；`retainSource=true` 的不会被删；`queued`/`running` 不会被删。本地 `STORAGE_DRIVER=local` 时可核对对象文件：

```powershell
docker compose exec api sh -lc "ls -l /data/uploads"
```

5. 验收完成后把 `.env` 改回默认值并重建 API，避免把加速阈值带入后续手工验证：

```dotenv
PARSE_SOURCE_SWEEP_INTERVAL_MS=3600000
PARSE_SOURCE_RETENTION_HOURS=24
```

```powershell
docker compose up -d --force-recreate api
```

记录：所用保留小时数与轮询间隔、job id、删除前后 DB 行、API sweep 日志行。若未观察到删除，记录原始日志与 DB 行，判为未通过，不猜测。

## 4. S2-3：Web 真实 PDF → 解析 → 趋势出现该点（E4）

### 4.1 启动前端

```powershell
pnpm install --frozen-lockfile
$env:IBD_API_BASE = "http://127.0.0.1:3000"
pnpm --filter @ibd/web dev
```

- 浏览器打开 http://localhost:5173/parse 。Vite 将 `/api` 代理到 `IBD_API_BASE`（默认 `http://127.0.0.1:3000`）。
- 若 5173 被占用，按 Vite 输出端口打开；API 必须已按第 2 节启动且 `/health` 为 200。

### 4.2 上传并观察

1. 在「批量 PDF 解析」页填写医院、检验日期（默认今天，可改为报告上的日期）、报告类型（血常规/生化/炎症指标）。
2. 选择一份**真实的检验/检查 PDF 报告**（含可解析的数值检验项；不要只用截图或空 PDF）。
3. 点击「开始批量解析」，等待状态完成。预期出现解析条数/前三项名称，页面提示「批量解析完成 · 云端原件默认用完即删 · 本机趋势已更新 1 份」。
4. 若失败，页面会显示失败原因（例如「解析会话失败（需先启动 API）」「未解析出检验项」「写回失败」）；记录原始文案和 API/worker 日志，不得当作成功。
5. 打开首页趋势 http://localhost:5173/ （路由 `/`，Trends），核对刚选检验日期出现该次记录/趋势点。

### 4.3 辅助证据（可选）

```powershell
docker compose logs api --tail 100
docker compose logs parse-worker --tail 100
docker compose exec postgres psql -U ibd -d ibd -c "SELECT id, status, "sourceDeleted", "retainSource", "updatedAt" FROM parse_jobs ORDER BY "updatedAt" DESC LIMIT 5;"
```

通过标准：真实 PDF 上传成功 → 解析结果为 done 且有数值项 → 趋势页出现该日期/该份记录的点 → 未出现「本机趋势保存失败」提示。记录 PDF 文件名/报告类型/日期、每步状态截图、趋势页截图。

## 5. S2-4：医生端授权查看与审计闭环（E3）

> **重要差异（代码事实）**：当前架构是**医生端生成授权码/二维码，患者 App 输入授权码授权**；App 未引入相机扫码依赖（`apps/mobile/pubspec.yaml` 无 mobile_scanner，`my_doctors_page.dart` 只有手工输入框，文案仍写「扫码/输入授权码」）。医生端可展示并下载二维码，但本机可走的完整闭环是**手工输入 32 位授权码**。因此本项只能按「二维码正确渲染 + 手工码授权闭环」记录；若要字面验收「App 扫码」，需要先补 App 侧扫码能力（另立变更），不得把手工闭环写成扫码通过。

### 5.1 启动三端

1. 后端：保持第 2 节的 `docker compose up -d`。
2. 医生端（新 PowerShell 窗口）：

```powershell
$env:IBD_API_BASE = "http://127.0.0.1:3000"
pnpm --filter @ibd/doctor-web dev
```

   浏览器打开 http://localhost:5174 （Vite 端口见控制台；`/api` 代理到 API）。
3. 患者端 App（真机与电脑同一 Wi-Fi，电脑局域网 IP 记作 `<LAN_IP>`，Windows 防火墙允许 3000 入站）：

```powershell
cd apps/mobile
flutter pub get
flutter run --dart-define=IBD_API_BASE=http://<LAN_IP>:3000
```

   App 在真机上不能用 `127.0.0.1` 访问电脑；若用 Android 模拟器，改用模拟器可访问的宿主机地址并确认端口映射。

### 5.2 医生注册与本地审核

1. 在医生端页面注册一个新医生账号（姓名、邮箱、密码≥8；医院/执业证号可选）。注册后处于 `pending`，登录会被拒绝（`doctor account not approved yet`）。
2. 本地验证用数据库把该账号置为已审核（**仅本地开发数据**，不是生产流程）：

```powershell
docker compose exec postgres psql -U ibd -d ibd -c "UPDATE doctors SET "reviewStatus"='approved' WHERE email='<注册邮箱>';"
```

   （当前 compose 未向 api 容器透传 `DOCTOR_ADMIN_TOKEN`，所以不能只手改 `.env` 调审核接口；如要验证管理审核接口，需另加本地 override 注入强随机 `DOCTOR_ADMIN_TOKEN` 后 `POST /api/v1/doctor/<id>/approve` 带 `x-admin-token` 头。不要写死 `dev-doctor-admin`。）
3. 医生端重新登录，确认页头显示医生姓名与「审核状态：approved」。

### 5.3 授权与查看

1. 患者 App：进入「分析 → 我的医生」附近入口（页面标题「我的医生」，含「扫码/输入授权码」区域）。先在 App 里录入至少一条可见数据（症状/检验等，取决于医生勾选的 scope），确保医生查看详情有内容。
2. 医生端：勾选授权范围（`labs`、`symptoms`、`alerts`、`summary` 的任意组合），点击「生成授权码」。
3. 预期页面出现：授权二维码图片（可下载 PNG）、明文 32 位授权码、`ibders-doctor-grant:` 前缀的完整 payload，以及过期时间。可用手机自带相机/扫码器确认二维码解出的内容与页面显示一致。
4. 患者 App：把**纯 32 位授权码**（不是带前缀的 payload）粘贴到「授权码」输入框，确认授权。若输入完整带前缀 payload 会失败（当前契约要求纯 code）；记录实际行为。
5. 医生端：刷新/重新加载患者列表，打开该授权记录详情。预期能看到按所勾选 scope 返回的结构化数据（而非纯 JSON 原文堆叠）；记录详情区块与截图。
6. 查看后，医生端「审计日志」应新增 `view` 记录（医生端审计卡片显示最近 100 条；患者 App 的授权/审计列表也有可见记录）；写一条医嘱/建议后可再核对 `note` 审计。若接口未就绪/无数据，页面显示占位说明，记录为未闭环，不得判通过。

### 5.4 S2-4 通过标准

- 医生注册→approved→登录成功；生成授权码返回二维码图片与 32 位 code；
- 患者 App 用 32 位 code 成功授权；医生端可见患者并查看结构化详情；
- 查看产生 `view` 审计（写建议产生 `note` 审计）且医生端/患者端至少一端可见；
- 如按字面要求「App 扫码」，当前构建不具备该能力：结论只能写「手工授权闭环通过 / 扫码能力缺失（既有缺口）」，并保留为未完成项。

## 6. 清理与复原

```powershell
docker compose stop
docker compose down
```

- `docker compose down` 删除容器/网络，保留 `pgdata`、`miniodata`、`uploads` 数据卷。
- `docker compose down -v` 会连同数据卷永久删除本地验证数据；只在你确认不需要数据后手动执行，本 Runbook 不默认执行。
- 停止自己启动的 Vite / Flutter 进程；`.env` 保留在本机且不入库。

## 7. 验收记录表（由用户填写）

| 项目 | 结论（通过/未通过/未执行） | 证据（时间、命令输出/截图路径、job id） |
|---|---|---|
| S2-1 compose config/up 健康 | 待填 | 待填 |
| S2-2 原件清理（默认或加速） | 待填 | 待填（保留小时数、日志、DB 行） |
| S2-3 真实 PDF→趋势点 | 待填 | 待填（PDF、步骤截图） |
| S2-4 医生授权/详情/审计 | 待填 | 待填（并注明是否仅手工码闭环） |

## 8. 已知阻塞/风险提示

1. **Docker 未安装**：S2-1..S2-4 维持 blocked；本文件不改变任务状态。
2. **redis healthcheck**：compose 的 `redis-cli ping` 未带密码认证参数；若因此 unhealthy 导致 API/worker 不启动，属于 compose 配置问题，需单独修复/审批。
3. **S2-4 字面动作与实现不一致**：当前无 App 端二维码扫描；医生端生成二维码，App 只能手工输入 code。
4. **医生审核**：注册后 `pending`，本地需手动批准；compose 未透传审核接口所需的管理员令牌。
5. **真实解析受外部 LLM 配置影响**：`.env` 中 `LLM_API_BASE` / `LLM_API_KEY` 为空时依赖 worker 的本地解析路径；若报告解析失败，保存原始失败原因与日志再判断，不归因猜测。
6. 用真实医院 PDF 时注意脱敏与本地存放，不要提交到仓库或上传到不可信服务。

## 9. 回滚/退出

- 停止服务：`docker compose down`（需要时再 `docker compose up -d`）；移除自己创建的 `.env` 或改回原值即可，无数据库迁移回滚需求。
- 若只想中止验收：不要 `down -v`，保留现场日志与数据卷供排查；然后在任务树中记录阻塞原因与已收集的证据。
