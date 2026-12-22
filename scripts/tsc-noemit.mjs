#!/usr/bin/env node
/**
 * 在 pnpm workspace 中以 --noEmit 运行 TypeScript 编译器（T8.6）。
 *
 * 为什么需要包装器，而不是直接写 "tsc --noEmit"：
 *   packages/api-client 与 packages/ui-tokens 是纯类型包，不声明 typescript
 *   devDependency —— 一旦声明就必须同步 pnpm-lock.yaml，而 lockfile 由主 agent
 *   统一维护（本任务不改 lockfile）。pnpm 的 node_modules/.bin 只暴露「本包声明过」
 *   的二进制，传递依赖的 tsc 不会出现在这两包的 PATH 里，直接写 tsc 会
 *   command not found，门禁形同虚设。
 *
 *   这里按固定顺序解析 TypeScript 包；解析不到就明确报错退出 2，而不是静默跳过。
 *
 * 用法：
 *   node scripts/tsc-noemit.mjs                  # 以当前目录为包根，跑 tsc --noEmit
 *   node scripts/tsc-noemit.mjs --if-no-sources  # 包内没有 .ts/.tsx 时打印跳过并退出 0
 */
import { spawnSync } from "node:child_process";
import { createRequire } from "node:module";
import { existsSync, readdirSync, statSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, "..");
const PKG_DIR = process.cwd();

const argv = process.argv.slice(2);
const ifNoSources = argv.includes("--if-no-sources");
const tscArgs = argv.filter((a) => a !== "--if-no-sources");

/** 按固定顺序解析 TypeScript 编译器入口。 */
function findTypeScript() {
  const require = createRequire(import.meta.url);
  const probes = [
    () => require.resolve("typescript/bin/tsc", { paths: [PKG_DIR, ROOT] }),
    () => require.resolve("typescript/lib/tsc.js", { paths: [PKG_DIR, ROOT] }),
  ];
  for (const probe of probes) {
    try {
      const resolved = probe();
      if (existsSync(resolved)) return resolved;
    } catch {
      /* 继续下一个候选 */
    }
  }
  // pnpm 提升位：node_modules/.pnpm/node_modules/typescript
  const hoisted = path.join(ROOT, "node_modules", ".pnpm", "node_modules", "typescript");
  for (const rel of ["bin/tsc", "lib/tsc.js"]) {
    const p = path.join(hoisted, rel);
    if (existsSync(p)) return p;
  }
  // 兜底：扫描 .pnpm 下的 typescript@* 目录（版本不确定时）
  const pnpmDir = path.join(ROOT, "node_modules", ".pnpm");
  if (existsSync(pnpmDir)) {
    const dirs = readdirSync(pnpmDir)
      .filter((d) => d.startsWith("typescript@"))
      .sort()
      .reverse();
    for (const d of dirs) {
      for (const rel of ["node_modules/typescript/bin/tsc", "node_modules/typescript/lib/tsc.js"]) {
        const p = path.join(pnpmDir, d, rel);
        if (existsSync(p)) return p;
      }
    }
  }
  return null;
}

/** 包内是否存在手写的 .ts/.tsx 源文件（排除 .d.ts 与构建产物）。 */
function hasTsSources(dir) {
  const stack = [dir];
  while (stack.length) {
    const cur = stack.pop();
    for (const name of readdirSync(cur)) {
      if (["node_modules", "dist", "build", ".dart_tool"].includes(name)) continue;
      const full = path.join(cur, name);
      const st = statSync(full);
      if (st.isDirectory()) stack.push(full);
      else if (/\.(ts|tsx|mts|cts)$/.test(name) && !name.endsWith(".d.ts")) return true;
    }
  }
  return false;
}

if (ifNoSources && !hasTsSources(PKG_DIR)) {
  console.log(`[typecheck] ${path.relative(ROOT, PKG_DIR)}：包内暂无 TS 源码，跳过（占位包）。`);
  process.exit(0);
}

const tsc = findTypeScript();
if (!tsc) {
  console.error(
    "[typecheck] 无法解析 TypeScript 编译器。\n" +
      "  期望位置：<包>/node_modules/typescript、<root>/node_modules/typescript、\n" +
      "            <root>/node_modules/.pnpm/node_modules/typescript。\n" +
      "  解除条件：在包内声明 typescript devDependency 并同步 pnpm-lock.yaml，\n" +
      '            然后把 package.json 的 typecheck 脚本改回 "tsc --noEmit"。',
  );
  process.exit(2);
}

console.log(`[typecheck] ${path.relative(ROOT, PKG_DIR)} · ${path.relative(ROOT, tsc)} --noEmit`);

const res = spawnSync(process.execPath, [tsc, "--noEmit", ...tscArgs], {
  cwd: PKG_DIR,
  encoding: "utf8",
  maxBuffer: 64 * 1024 * 1024,
});

process.stdout.write(res.stdout || "");
process.stderr.write(res.stderr || "");
if (res.error) {
  console.error(`[typecheck] 启动 tsc 失败：${res.error.message}`);
  process.exit(2);
}
process.exit(res.status ?? 1);
