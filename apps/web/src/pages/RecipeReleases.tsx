/**
 * M-28 发布与版本历史。
 *
 * 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §4.2 / §5
 *   POST /recipe-content/releases  → 快照当前全部 published 食谱，version = YYYY.MM.DD.N
 *   GET  /recipe-content/releases  → {items:[...]}（不含 pack 正文）
 *   GET  /recipe-content/pack/manifest（公开）→ 当前发布版本的 manifest；从未发布过 404
 *
 * 页面顶部的「App 当前可见版本」走的是公开 manifest 端点，用来确认发布是否真的生效。
 */
import { useCallback, useEffect, useState } from "react";
import type { IbdApiClient } from "@ibd/api-client";
import type { RecipeContentRelease } from "@ibd/domain-types";
import RecipeAdminGate from "../components/RecipeAdminGate";
import { errorText } from "../lib/recipe-content-auth";
import { toRecipeContentRelease, toRecipeContentReleases } from "../lib/recipe-content";

export default function RecipeReleases() {
  return (
    <RecipeAdminGate
      title="发布与版本"
      hint="发布 = 把当前全部「已发布」食谱打成不可变快照（版本号 YYYY.MM.DD.N）。App 下次启动比对 manifest 版本后同步；发布说明会记进版本历史。"
    >
      {(client) => <RecipeReleasesBody client={client} />}
    </RecipeAdminGate>
  );
}

function RecipeReleasesBody({ client }: { client: IbdApiClient }) {
  const [releases, setReleases] = useState<RecipeContentRelease[]>([]);
  const [manifest, setManifest] = useState<Record<string, unknown> | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  const [note, setNote] = useState("");
  const [minAppVersion, setMinAppVersion] = useState("");
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [releaseRaw, manifestRaw] = await Promise.all([
        client.recipeContentReleases(),
        client.recipeContentPackManifest(),
      ]);
      setReleases(toRecipeContentReleases(releaseRaw));
      setManifest(manifestRaw);
    } catch (e) {
      setError(`版本列表加载失败：${errorText(e)}`);
    } finally {
      setLoading(false);
    }
  }, [client]);

  useEffect(() => {
    void load();
  }, [load]);

  const publish = async () => {
    setBusy(true);
    setError(null);
    setMsg(null);
    try {
      const created = toRecipeContentRelease(
        await client.recipeContentPublishRelease({
          ...(note.trim() ? { note: note.trim() } : {}),
          ...(minAppVersion.trim() ? { minAppVersion: minAppVersion.trim() } : {}),
        }),
      );
      setMsg(
        `已发布新版本 ${created.version}：${created.recipeCount} 道食谱，checksum ${created.checksum.slice(0, 12)}…`,
      );
      setNote("");
      await load();
    } catch (e) {
      setError(`发布失败：${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };

  const manifestRecipeCount = manifest ? Number(manifest["recipe_count"] ?? 0) : 0;

  return (
    <div>
      <div className="card">
        <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>App 当前可见版本（公开 manifest 端点）</h2>
        {manifest === null ? (
          <div className="msg">尚未发布过任何版本（App 端回退到内置种子内容）。</div>
        ) : (
          <ul style={{ margin: 0, fontSize: 13 }}>
            <li>version：{String(manifest["version"] ?? "—")}</li>
            <li>
              recipe_count：{manifestRecipeCount} · label_count：
              {String(manifest["label_count"] ?? "—")}
            </li>
            <li>min_app_version：{String(manifest["min_app_version"] ?? "—")}</li>
            <li>checksum：{String(manifest["checksum"] ?? "—")}</li>
            <li>published_at：{String(manifest["published_at"] ?? "—")}</li>
          </ul>
        )}
      </div>

      <div className="card">
        <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>发布新版本</h2>
        <p className="msg">
          只会快照状态为「已发布」的食谱；草稿与归档不会进包。没有已发布食谱时服务端会拒绝发布。
        </p>
        <label style={{ display: "block", marginBottom: 8 }}>
          <span style={{ display: "block", marginBottom: 4 }}>发布说明 note</span>
          <textarea
            value={note}
            placeholder="例如：新增 12 道低纤维食谱，修正 3 道配料用量"
            onChange={(e) => setNote(e.target.value)}
          />
        </label>
        <div className="row">
          <label>
            最低 App 版本 min_app_version（可选，留空用服务端默认）{" "}
            <input
              type="text"
              value={minAppVersion}
              placeholder="例如 0.3.0"
              onChange={(e) => setMinAppVersion(e.target.value)}
            />
          </label>
          <button type="button" onClick={() => void publish()} disabled={busy}>
            {busy ? "发布中…" : "发布新版本"}
          </button>
          <button type="button" className="ghost" onClick={() => void load()} disabled={loading}>
            刷新
          </button>
        </div>
        {msg && <div className="msg">{msg}</div>}
        {error && <div className="msg err">{error}</div>}
      </div>

      <div className="card">
        <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>版本历史（{releases.length} 个）</h2>
        {releases.length === 0 && <div className="msg">还没有发布过任何版本。</div>}
        {releases.length > 0 && (
          <table>
            <thead>
              <tr>
                <th>版本</th>
                <th>食谱数</th>
                <th>最低 App 版本</th>
                <th>checksum</th>
                <th>发布时间</th>
                <th>发布说明</th>
              </tr>
            </thead>
            <tbody>
              {releases.map((release) => (
                <tr key={release.id || release.version}>
                  <td>{release.version}</td>
                  <td>{release.recipeCount}</td>
                  <td>{release.minAppVersion || "—"}</td>
                  <td style={{ fontSize: 12 }}>
                    {release.checksum ? `${release.checksum.slice(0, 16)}…` : "—"}
                  </td>
                  <td>
                    {release.publishedAt ? release.publishedAt.slice(0, 16).replace("T", " ") : "—"}
                  </td>
                  <td style={{ fontSize: 12 }}>{release.note ?? "—"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
}
