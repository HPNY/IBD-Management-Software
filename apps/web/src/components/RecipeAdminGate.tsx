/**
 * M-28 管理端登录门禁。
 *
 * 管理端接口要求 `content` / `full` scope，Web 没有匿名会话可用，
 * 所以每个管理页面外面套一层：未登录渲染登录卡片，已登录把带 token 的 client 交给页面。
 */
import { useState, type ReactNode } from "react";
import type { IbdApiClient } from "@ibd/api-client";
import { errorText, useRecipeContentAuth } from "../lib/recipe-content-auth";

interface RecipeAdminGateProps {
  /** 页面标题（登录态与已登录态都渲染，避免未登录时白屏没有上下文）。 */
  title: string;
  hint: string;
  children: (client: IbdApiClient) => ReactNode;
}

export default function RecipeAdminGate({ title, hint, children }: RecipeAdminGateProps) {
  const auth = useRecipeContentAuth();
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (!auth.authed || !auth.client) {
    const submit = async () => {
      setBusy(true);
      setError(null);
      try {
        await auth.login(phone, code);
      } catch (e) {
        setError(`登录失败：${errorText(e)}`);
      } finally {
        setBusy(false);
      }
    };
    return (
      <div>
        <h1>{title}</h1>
        <p className="hint">{hint}</p>
        <div className="card">
          <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>管理端登录</h2>
          <p className="msg">
            食谱内容管理接口要求 content / full scope，需要用管理员账号登录。开发环境验证码为
            123456。
          </p>
          <div className="row">
            <label>
              手机号{" "}
              <input
                type="text"
                value={phone}
                placeholder="管理员手机号"
                onChange={(e) => setPhone(e.target.value)}
              />
            </label>
            <label>
              验证码{" "}
              <input
                type="text"
                value={code}
                placeholder="短信验证码"
                onChange={(e) => setCode(e.target.value)}
              />
            </label>
            <button
              type="button"
              onClick={() => void submit()}
              disabled={busy || !phone.trim() || !code.trim()}
            >
              {busy ? "登录中…" : "登录"}
            </button>
          </div>
          {error && <div className="msg err">{error}</div>}
        </div>
      </div>
    );
  }

  return (
    <div>
      <h1>{title}</h1>
      <p className="hint">{hint}</p>
      <div className="row" style={{ justifyContent: "flex-end" }}>
        <button type="button" className="ghost" onClick={auth.logout}>
          退出登录
        </button>
      </div>
      {children(auth.client)}
    </div>
  );
}
