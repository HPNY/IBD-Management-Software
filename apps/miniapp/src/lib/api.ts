import {
  createClient,
  createSessionProof,
  IDENTITY_STORAGE_KEY,
  newAppUserId,
  type IbdApiClient,
  type PopSigner,
  type SessionResponse,
} from "@ibd/api-client";
import {
  getOrCreateMiniappPopSigner,
  saveStoredSessionNonce,
  takeStoredSessionNonce,
  type PopStorage,
} from "./pop";

export const MINIAPP_API_BASE = process.env.IBD_API_BASE ?? "http://127.0.0.1:3000";

let _appUserId: string | null = null;
let _token: string | null = null;
/**
 * 会话建立的 single-flight：同页并发 apiWithSession 在无 _token 时共享同一个换会话 Promise，
 * 只发起一次 parse-session（避免并发各换一次会话、重复消费一次性 nonce 或后完成者覆盖 token）。
 * 无论成功或失败，落定后清除自身；失败不设置 _token，下一次调用可重试。
 */
let _sessionPromise: Promise<string> | null = null;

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
 * S5-1c：带 PoP 三元组换取会话（parseSession body 注入 devicePubKey/popNonce/popSignature）。
 * nonce 一次性：优先取上次会话响应保存的 nonce，读后立即从存储删除；无可用值时由
 * signer.nextNonce() 新随机 16 字节。旧 nonce 被服务端拒绝时丢弃并改用新随机 nonce 重试一次。
 * 成功后保存本次响应下发的 nonce，供下一次换会话一次性使用。
 */
export async function parseMiniappSession(
  client: IbdApiClient,
  appUserId: string,
  signer: PopSigner,
  opts: { storage?: PopStorage } = {},
): Promise<SessionResponse> {
  const storedNonce = takeStoredSessionNonce(appUserId, opts);
  let session: SessionResponse;
  if (storedNonce) {
    try {
      session = await client.parseSession(await createSessionProof(signer, appUserId, storedNonce));
    } catch {
      // 上次响应保存的 nonce 已被消费/过期：失败即丢弃，改用新随机 nonce（旧值已在取出时删除）。
      session = await client.parseSession(await createSessionProof(signer, appUserId));
    }
  } else {
    session = await client.parseSession(await createSessionProof(signer, appUserId));
  }
  saveStoredSessionNonce(appUserId, session.nonce, opts);
  return session;
}

/**
 * H23：受保护接口（如 /labs）需要 Bearer token。
 * 小程序此前直接调 listLabs，从不取 token → 永远 401。
 * S5-1c：每次调用都取得当前 appUserId 绑定的设备 PopSigner 注入 client；
 * 会话请求带三元组，之后的每个带 token 的受保护请求由 api-client 动态加 X-PoP。
 */
export async function apiWithSession(): Promise<IbdApiClient> {
  const appUserId = getAppUserId();
  const client = api();
  const signer = await getOrCreateMiniappPopSigner(appUserId);
  client.setPopSigner(signer);

  let token = _token;
  if (!token) {
    // 先查 _sessionPromise 并同步创建/缓存 pending：并发调用（即使都在 signer await 后才恢复）
    // 也只会有一个调用发起 parse-session，其余加入同一个会话 Promise 并拿到同一 token。
    if (!_sessionPromise) {
      const pending = (async (): Promise<string> => {
        const session = await parseMiniappSession(client, appUserId, signer);
        _token = session.accessToken;
        return session.accessToken;
      })();
      _sessionPromise = pending;
      const clearSettled = () => {
        if (_sessionPromise === pending) _sessionPromise = null;
      };
      pending.then(clearSettled, clearSettled);
    }
    token = await _sessionPromise;
  }
  client.setToken(token);
  return client;
}
