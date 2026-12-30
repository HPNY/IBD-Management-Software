/**
 * M-28 食谱内容管理端鉴权（Web）。
 *
 * 背景：管理端接口要求 `RequireScope("full", "content")`（见
 * services/api/src/modules/recipe-content/recipe-content.admin.controller.ts），
 * 而现有 parse/sync/push/community 短会话都不是 full scope。所以这里走
 * `POST /api/v1/auth/login`（手机 + 验证码，开发环境验证码 123456）拿 full token。
 *
 * 两个实现要点：
 * 1. **不注入 PoP signer**：full token 由登录签发、JWT 里没有 popKeyHash，
 *    服务端 jwt-auth.guard 只在存在 popKeyHash 时才校验 X-PoP，因此不需要设备密钥
 *    （也避免 getWebPopSigner 的 fail-closed 把后台页面一起打挂）。
 * 2. **token 只放 sessionStorage**：关标签页即失效，不写 localStorage，避免长期凭据落盘。
 */
import { useCallback, useMemo, useState } from "react";
import {
  createClient,
  IDENTITY_STORAGE_KEY,
  newAppUserId,
  type IbdApiClient,
} from "@ibd/api-client";

/** sessionStorage 键：管理端 access token。 */
export const RECIPE_CONTENT_TOKEN_KEY = "ibd_web_content_token";

/** 把任意异常转成可读文本（接口错误里带 METHOD PATH → STATUS body）。 */
export function errorText(e: unknown): string {
  if (e instanceof Error) return e.message;
  if (typeof e === "string") return e;
  try {
    return JSON.stringify(e);
  } catch {
    return String(e);
  }
}

/** 是否鉴权类错误（token 过期 / scope 不足）→ 自动登出并提示重新登录。 */
export function isAuthError(e: unknown): boolean {
  const text = errorText(e);
  return /\b(401|403)\b/.test(text) || /unauthorized|forbidden/i.test(text);
}

/** 与 Skill 社区共用同一个匿名身份键（PoP 密钥按 appUserId 分开，互不影响）。 */
function contentAppUserId(): string {
  const existing = localStorage.getItem(IDENTITY_STORAGE_KEY);
  if (existing) return existing;
  const uid = newAppUserId();
  localStorage.setItem(IDENTITY_STORAGE_KEY, uid);
  return uid;
}

export function getStoredContentToken(): string | null {
  try {
    return sessionStorage.getItem(RECIPE_CONTENT_TOKEN_KEY);
  } catch {
    return null;
  }
}

export function setStoredContentToken(token: string | null): void {
  try {
    if (token) sessionStorage.setItem(RECIPE_CONTENT_TOKEN_KEY, token);
    else sessionStorage.removeItem(RECIPE_CONTENT_TOKEN_KEY);
  } catch {
    // 隐私模式下 sessionStorage 可能不可用：token 仍留在 React state 里，本次会话可用。
  }
}

/** 建一个管理端 client（带 token）。不注入 PoP signer，见文件头说明 1。 */
export function createRecipeContentClient(token: string | null): IbdApiClient {
  const api = createClient({
    baseUrl: import.meta.env.VITE_IBD_API_BASE ?? "",
    appUserId: contentAppUserId(),
  });
  if (token) api.setToken(token);
  return api;
}

/** 手机 + 验证码登录，成功返回 accessToken（同时写入 sessionStorage）。 */
export async function loginRecipeContentAdmin(phone: string, code: string): Promise<string> {
  const api = createRecipeContentClient(null);
  const session = await api.loginWithPhone({ phone: phone.trim(), code: code.trim() });
  setStoredContentToken(session.accessToken);
  return session.accessToken;
}

export interface RecipeContentAuth {
  /** 已登录时为带 token 的 client；未登录为 null（此时页面应渲染登录卡片）。 */
  client: IbdApiClient | null;
  authed: boolean;
  login: (phone: string, code: string) => Promise<void>;
  logout: () => void;
  /** 捕获请求异常：鉴权类错误自动登出，返回「是否已因鉴权失败登出」。 */
  handleError: (e: unknown) => boolean;
}

export function useRecipeContentAuth(): RecipeContentAuth {
  const [token, setToken] = useState<string | null>(() => getStoredContentToken());

  const client = useMemo(() => (token ? createRecipeContentClient(token) : null), [token]);

  const login = useCallback(async (phone: string, code: string) => {
    const next = await loginRecipeContentAdmin(phone, code);
    setToken(next);
  }, []);

  const logout = useCallback(() => {
    setStoredContentToken(null);
    setToken(null);
  }, []);

  const handleError = useCallback((e: unknown) => {
    if (!isAuthError(e)) return false;
    setStoredContentToken(null);
    setToken(null);
    return true;
  }, []);

  return { client, authed: client !== null, login, logout, handleError };
}
