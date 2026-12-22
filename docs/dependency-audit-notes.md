# 依赖审计已知项记录（T0.4）

- 任务号：T0.4（裁决：开工 / 2a 门禁改 `--prod` / 3a swiper override）
- 日期：2026-10-26
- 门禁现状：CI 执行 `pnpm audit --prod --audit-level=high`，**生产依赖 high+ 为零**（余 12 moderate）。
- 全量审计基线：106 个（9 low / 54 moderate / 38 high / 5 critical）→ 治理后 73 个（7 low / 46 moderate / 18 high / 2 critical）。

## 已治本（pnpm overrides，见根 package.json）

生产链：body-parser 1.20.9、multer 2.5.0、proxy-addr 2.0.8、source-map-js 1.2.2、lodash/lodash-es 4.18.1、brace-expansion@2 2.1.7、js-yaml@4 4.3.2、form-data@2 2.5.6、swiper 12.2.0（裁决 3a）。
dev 链 patch 级：follow-redirects 1.16.x、glob@10 10.5.x。
多主版本包均采用定向 override（`pkg@<major>`），其它主版本（js-yaml@3、form-data@4、brace-expansion@1、glob@7）未受影响（锁文件已核验）。

## 已知 dev 构建链遗留项（不阻塞 --prod 门禁；随工具链升级任务复查）

| 包 | 级别 | 现版本 | 处置说明 |
|----|------|--------|---------|
| decompress | critical | Taro CLI 链 | **无补丁版本**（上游未修），dev-only |
| node-forge | high | Taro webpack5-runner 链 | **无补丁版本**，dev-only |
| git-clone | high | Taro CLI 链 | **无补丁版本**，dev-only |
| html-minifier | high | Taro webpack5-runner 链 | **无补丁版本**，dev-only |
| vite | high | 5.4.x | 补丁仅 >=6.4.3，需 Vite 大版本升级（web/doctor-web 工具链） |
| webpack-dev-middleware | high | 5.x | 补丁仅 >=7.4.6，随 webpack 工具链升级 |
| serialize-javascript | high | 6.x | 补丁仅 >=7.0.3，随 webpack 工具链升级 |
| http-cache-semantics | high | 3.x | 补丁仅 >=4.1.1，3.x 线无补丁，随 webpack-dev-middleware 升级 |
| postcss | high | 7.x（旧工具链） | 补丁仅 >=8.5.12，随 Taro/webpack 工具链升级 |
| tmp | high | 0.0.x | 补丁仅 >=0.2.6，随 Taro CLI 升级 |
| adm-zip | high | 0.4.x | 补丁 >=0.6.0（0.x 线兼容风险），随 Taro CLI 升级 |

> 以上全部位于 `apps/miniapp` 的 Taro 构建工具链（devDependencies 或其传递依赖），不进入生产运行时。

## 验证状态与 BLOCKED

- ✅ `pnpm audit --prod --audit-level=high`：0 high/critical（12 moderate）。
- ✅ `pnpm build:api`、全仓 `pnpm typecheck`（5 包）、6 项 API smoke：全过。
- ✅ **swiper 12 override 构建集成验证（T0.5 内完成，符合"限期验证"裁决）**：miniapp 构建已修复（补 babel.config.js + babel-preset-taro + 工作区 TS loader 规则），`build:weapp` 编译成功，产物 `dist/taro.js` 含 swiper 12.2.0 编译代码、`dist/common.js` 含 @ibd/api-client 运行时代码。
- ⚠️ 遗留（既有 BLOCKED）：swiper 12 的**运行时**行为需微信开发者工具/真机验证，随 T2.4/T2.5 真机验收执行。

## 后续建议

- ~~T0.5：修复 miniapp 构建~~ **已完成**（2026-10-26，`task/t0.5-miniapp-build-fix`）。
- T21（裁决 3，P1 之后执行）：dev 工具链升级（Taro/Vite/webpack 链）消化上表遗留项，**完成后门禁收紧回全量 `pnpm audit --audit-level=high`**。

## 2026-11-13 新增 high：joi（Taro 生产链）

- **公告**：GHSA-4528-x5fx-h6hg —— `joi` 的 `string().email({ multiple: true })` 存在二次时间复杂度，可被构造输入造成 DoS。
- **影响版本**：`>=17.1.1 <17.13.9`；修复版本 `>=17.13.9`。
- **进入路径**：`apps/miniapp > @tarojs/plugin-framework-react@3.6.34 > @tarojs/service@3.6.34 > joi@17.13.8`（另有 `plugin-platform-weapp` 同源路径）。
- **处置**：根 `pnpm.overrides` 增加 `"joi@>=17.1.1 <17.13.9": "17.13.9"`，仅提升补丁版本，不跨主版本。
- **验证（2026-11-13）**：`pnpm install` 成功；`pnpm audit --prod --audit-level=high` → **0 high / 0 critical，15 moderate**（moderate 低于门禁阈值）。
- **说明**：该公告在 2026-11-13 的 advisory 库更新后出现，导致 main 及所有分支的 `API build & smoke` 在「Dependency audit」步骤统一变红；本修复解除该基线阻塞。

## 2026-12-22 新增 4 high + 1 critical（advisory 库更新，生产链）

首轮推送（`2a18de3`）后 `CI / API build & smoke` 在「Dependency audit」步骤失败：`pnpm audit --prod --audit-level=high` 报 26 项（21 moderate / 4 high / 1 critical），与 2026-11-13 joi 同类，是 advisory 库更新后的基线阻塞，非本次整改代码引入。本地复现一致。

| 级别 | 包 | 现版本 | 修复版本 | 公告 | 进入路径 | 处置 |
|---|---|---|---|---|---|---|
| critical | cross-spawn | 7.0.6 | >=7.1.0 | GHSA-ghv9-86vm-4v8m | apps/miniapp > @tarojs/* > @tarojs/helper > cross-spawn | 根 overrides `cross-spawn@>=7.0.0 <7.1.1` → 7.1.2 |
| high | cross-spawn | 7.0.6 | >=7.1.0 | GHSA-m6qr-m48x-3xhh | 同上 | 同上 |
| high | cross-spawn | 7.0.6 | >=7.1.1 | GHSA-w3gc-668g-rf8f | 同上 | 同上 |
| high | react-router | 6.30.6 | >=7.18.3 | GHSA-x8j4-g9rr-8j87（ReDoS） | apps/web > react-router-dom@6.30.6 > react-router | apps/web 依赖 `react-router-dom` ^6.26.0 → ^7.18.8（仅用 BrowserRouter/Link/useLocation/NavLink/Routes/Route，v7 兼容） |
| high | unzipper | 0.10.14 | >=0.12.5 | GHSA-2756-j7rr-9464（Zip Slip） | apps/web > exceljs@4.4.0 > unzipper | 根 overrides `unzipper@<=0.12.4` → 0.12.5 |

- **验证（2026-12-22）**：`pnpm install` 成功；`pnpm audit --prod --audit-level=high` → exit 0，**0 high / 0 critical，18 moderate**（低于阈值）。
- `pnpm typecheck`、`pnpm lint`（0 error）、`pnpm --filter @ibd/api build`、`pnpm --filter @ibd/web build` + `check:bundle`（entry 4968B）、`pnpm --filter @ibd/doctor-web build`、`pnpm --filter @ibd/miniapp build:weapp`、`pnpm --filter @ibd/web test:parse-items` 全过。
- 说明：`react-router-dom` 6→7 为跨主版本升级；本仓用法均为 v7 保留 API，构建与类型检查通过。运行时路由切换未做浏览器级自动化验证（CI 无 Web E2E）。
- 本机提示：`vite build` 若报 `[vite:esbuild-transpile] remove ...esbuild-<hash>: Access is denied`，把 `TEMP`/`TMP` 指到仓库内临时目录（构建后删除）即可，与依赖改动无关。
