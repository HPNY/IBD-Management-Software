# B5 实施报告（索引）

> 完整实施记录见 [`docs/IBDers-remediation/B5.md`](./B5.md) 的 **§5 实施记录**（改动清单 5.1 / 验收结果 A1–A11 5.2 / 偏差说明 5.3 / S3 设计草案 5.4 / 回滚 5.5）。本文件只是任务板要求的落点，不重复内容。

## 结论速览

| 项 | 结论 |
| --- | --- |
| S1 parse 归属校验 | 完成。`parse.service.ts:82-88`、`:213-214` 改用 `resolveOwnedPatientId`；先 RED（IDOR 复现）后 GREEN（他人 patientId → 404） |
| S1 env-guard | 完成。黑名单改占位值识别（`change-me`/`changeme`/`dev-`/`test-`），`NODE_ENV` 归一化（`production`/`prod`），`REDIS_PASSWORD` 生产必填 |
| S1 worker 加固 | 完成。`X-Parse-Worker-Token` + `hmac.compare_digest`，缺 token 拒绝启动；`rediss://` 与 `/db` 支持；compose 删 6379 宿主端口 |
| S2 device-pop 公钥 | 完成。裸 32 字节 + 12 字节 SPKI 头 `302a300506032b6570032100` 统一处理，`isValidPublicKey` 与 `verifyEd25519` 同源 |
| S2 抢注防护 | 完成。同 `appUserId` 换公钥 → 409 |
| S2 REQUIRE_POP | **未改默认值**（按 U4/U5），新增 `REQUIRE_POP_AUDIT` 观察模式 |
| S3 客户端 PoP / P1-14 换机恢复 | 只出设计（B5.md §5.4），未改客户端代码 |
| 未 commit / 未 push | 是 |

## 阻塞与需追认

1. **A10 未执行**：本机无 docker，`docker compose config/up` 无法跑。
2. **D4 需 lead 决策**：`scripts/ci-fullstack.sh:29` 启动 worker 未设 `PARSE_WORKER_TOKEN`，会导致 CI 的 `e2e-backup-ai.mjs` 步骤失败；该文件不在允许改动清单内。
3. **D1 需追认**：`services/api/scripts/env-guard-smoke.ts` 超出允许清单，但为 A4/A5 的唯一回归网。

文档结束。