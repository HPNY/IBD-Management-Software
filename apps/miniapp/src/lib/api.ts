import {
  createClient,
  IDENTITY_STORAGE_KEY,
  newAppUserId,
} from "@ibd/api-client";

export const MINIAPP_API_BASE = process.env.IBD_API_BASE ?? "http://127.0.0.1:3000";

let _appUserId: string | null = null;
let _token: string | null = null;

export function getAppUserId(): string {
  if (_appUserId) return _appUserId;
  try {
    // 老用户（值形如 wx-<hex>-<rand>）继续沿用原值，避免升级后身份跳变。
    const cached = wx.getStorageSync(IDENTITY_STORAGE_KEY) as string;
    if (cached) {
      _appUserId = cached;
      return cached;
    }
  } catch {
    /* ignore */
  }
  // P1-7：改为 UUID v4，与 App 的 ibd_app_user_uuid 值格式一致（同一个键不再同名不同义）。
  const uuid = newAppUserId();
  try {
    wx.setStorageSync(IDENTITY_STORAGE_KEY, uuid);
  } catch {
    /* ignore */
  }
  _appUserId = uuid;
  return uuid;
}

export function api() {
  return createClient({
    baseUrl: MINIAPP_API_BASE,
    appUserId: getAppUserId(),
    fetchImpl: (input, init) =>
      new Promise((resolve, reject) => {
        wx.request({
          url: String(input),
          method: (init?.method as WechatMiniprogram.RequestOption["method"]) ?? "GET",
          header: (init?.headers as Record<string, string>) ?? {},
          data: init?.body ? JSON.parse(String(init.body)) : undefined,
          success: (res) => {
            resolve({
              ok: res.statusCode >= 200 && res.statusCode < 300,
              status: res.statusCode,
              text: async () => JSON.stringify(res.data),
              json: async () => res.data,
            } as Response);
          },
          fail: reject,
        });
      }) as Promise<Response>,
  });
}

/**
 * H23：受保护接口（如 /labs）需要 Bearer token。
 * 小程序此前直接调 listLabs，从不取 token → 永远 401。
 * 这里先换短时解析会话，再复用 token。
 */
export async function apiWithSession() {
  const client = api();
  if (!_token) {
    const session = await client.parseSession();
    _token = session.accessToken;
  }
  client.setToken(_token);
  return client;
}
