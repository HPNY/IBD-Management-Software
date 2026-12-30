// 共享 API 客户端（小程序 / PC Web / 医生端）
// 类型来自 @ibd/domain-types；契约见 openapi.yaml

import { createPopHeader } from "./pop";
import type { PopSigner, PopSessionProof, SessionResponse } from "./pop";
import {
  RECIPE_CONTENT_API_PREFIX,
  recipeContentQuery,
  type RecipeContentDeleteWire,
  type RecipeContentEnvelope,
  type RecipeContentImportResultWire,
  type RecipeContentLabelDictWire,
  type RecipeContentListParams,
  type RecipeContentPublishInput,
  type RecipeContentRecipeWire,
  type RecipeContentReleaseWire,
  type RecipeContentReviewWire,
} from "./recipe-content";

export * from "./pop";
export * from "./recipe-content";

// 无 @types/node：窄化 process 形状，兼容浏览器 typeof 守卫。
declare const process: { env?: Record<string, string | undefined> } | undefined;

export const API_BASE =
  (typeof process !== "undefined" && process.env?.IBD_API_BASE) || "http://localhost:3000";

/**
 * P1-7：三端身份与本机数据键的唯一来源。
 * 小程序与 App 曾共用同一个 storage 键却写入不同格式（wx-… vs UUID v4），
 * 这里收敛为常量 + 生成函数，消除「同名不同义」。
 */
export const IDENTITY_STORAGE_KEY = "ibd_app_user_uuid";

export const LOCAL_DATA_KEYS = {
  checkins: "ibd_mini_checkins",
  injections: "ibd_mini_injections",
  webLabs: "ibd_web_labs",
  webClinical: "ibd_web_clinical",
  webSkills: "ibd_web_skills",
} as const;

const UUID_V4_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

/** 生成 UUID v4（小程序无 crypto.randomUUID，用 Math.random 实现同格式）。 */
export function newAppUserId(): string {
  const hex = "0123456789abcdef";
  let out = "";
  for (let i = 0; i < 36; i += 1) {
    if (i === 8 || i === 13 || i === 18 || i === 23) out += "-";
    else if (i === 14) out += "4";
    else if (i === 19) out += hex.charAt(8 + Math.floor(Math.random() * 4));
    else out += hex.charAt(Math.floor(Math.random() * 16));
  }
  return out;
}

export function isUuidV4(value: string): boolean {
  return UUID_V4_RE.test(value);
}

/** 与 docs/backup-export-convention.md 的 17 个顶层键对齐。 */
export const BACKUP_KEYS = [
  "labs",
  "medications",
  "adverseEvents",
  "injections",
  "medicationCheckins",
  "symptoms",
  "bathroom",
  "surveys",
  "exams",
  "surgeries",
  "foodLogs",
  "drugReviews",
  "parseReviewQueue",
  "processedPdfLog",
  "medicationChanges",
  "todos",
  "localSkillCount",
] as const;

export const BACKUP_FORMAT_V2 = "ibders.backup.v2";
export const BACKUP_SCHEMA_VERSION = 2;

export type DecodeBackupResult =
  { ok: true; data: Record<string, unknown> } | { ok: false; reason: string };

/** 只保留契约内的 17 个键，其余字段一律丢弃（防止把任意 JSON 当备份导入）。 */
export function encodeBackup(payload: Record<string, unknown>): string {
  const clean: Record<string, unknown> = {
    format: BACKUP_FORMAT_V2,
    schemaVersion: BACKUP_SCHEMA_VERSION,
  };
  for (const k of BACKUP_KEYS) {
    if (payload[k] !== undefined) clean[k] = payload[k];
  }
  return JSON.stringify(clean, null, 2);
}

export function decodeBackup(text: string): DecodeBackupResult {
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch (e) {
    return { ok: false, reason: `不是合法 JSON：${String(e)}` };
  }
  if (!raw || typeof raw !== "object") return { ok: false, reason: "备份内容不是对象" };
  const obj = raw as Record<string, unknown>;
  const format = typeof obj.format === "string" ? obj.format : "";
  if (!format.startsWith("ibders.backup.")) {
    return { ok: false, reason: `format 不是 ibders.backup.*：${format || "(缺失)"}` };
  }
  if (obj.schemaVersion !== BACKUP_SCHEMA_VERSION) {
    return {
      ok: false,
      reason: `schemaVersion 期望 ${BACKUP_SCHEMA_VERSION}，实际 ${String(obj.schemaVersion)}`,
    };
  }
  const data: Record<string, unknown> = {};
  for (const k of BACKUP_KEYS) {
    const v = obj[k];
    if (Array.isArray(v) || (k === "localSkillCount" && typeof v === "number")) data[k] = v;
  }
  return { ok: true, data };
}

/**
 * 按 id 主键幂等合并：已存在的 id 跳过（对齐 App importFromJsonString 语义，避免导入造成数据回滚）。
 */
export function mergeBackup(
  local: Record<string, unknown>,
  incoming: Record<string, unknown>,
): { data: Record<string, unknown>; added: number; skipped: number } {
  let added = 0;
  let skipped = 0;
  const data: Record<string, unknown> = { ...local };
  for (const key of Object.keys(incoming)) {
    const inc = incoming[key];
    if (!Array.isArray(inc)) {
      data[key] = inc;
      continue;
    }
    const cur = Array.isArray(data[key]) ? (data[key] as unknown[]) : [];
    const seen = new Set(
      cur.map((r) => (r && typeof r === "object" ? String((r as { id?: unknown }).id ?? "") : "")),
    );
    const merged = [...cur];
    for (const row of inc) {
      const id = row && typeof row === "object" ? String((row as { id?: unknown }).id ?? "") : "";
      if (!id || seen.has(id)) {
        skipped += 1;
        continue;
      }
      seen.add(id);
      merged.push(row);
      added += 1;
    }
    data[key] = merged;
  }
  return { data, added, skipped };
}

export interface ApiClientOptions {
  baseUrl?: string;
  accessToken?: string;
  appUserId?: string;
  fetchImpl?: typeof fetch;
  /** 可选 PoP 签名器：注入后，带 accessToken 的请求会自动附加 X-PoP 头。 */
  popSigner?: PopSigner;
}

export interface LabItemDto {
  nameNorm: string;
  nameRaw?: string;
  value: number;
  unit?: string;
  refMin?: number;
  refMax?: number;
  flag?: "high" | "low" | null;
}

export interface ParseJobDto {
  id: string;
  status: string;
  objectKey: string;
  items?: unknown[];
  /** T2：解析引擎（skill|ai）；旧任务无此字段 */
  engine?: string | null;
  sourceDeleted?: boolean;
  error?: string | null;
}

export interface ExamDto {
  id: string;
  patientId?: string;
  date: string;
  /** 报告原名称 */
  type: string;
  /** 六值编码 */
  typeCode?: string;
  bodyPart?: string | null;
  findings?: string | null;
  diagnosis?: string | null;
  activityScore?: {
    scoreType?: string | null;
    scoreValue?: number | null;
    scoreRaw?: string | null;
    tableVersion?: string | null;
  } | null;
  /** 报告索引（对象键/相对路径）；原件可删、索引保留 */
  reportPath?: string | null;
  reportOriginDeleted?: boolean;
  /** 幂等键 exam|日期|typeCode；重复提交返回已有行 */
  clientRecordKey?: string;
  comparison?: string | null;
  deviceId?: string;
  hlcWallMs?: number;
  hlcCounter?: number;
  /** 仅 POST 返回：命中已有行时为 true，未新增记录 */
  duplicate?: boolean;
}

// ---------- 症状日记（/api/v1/symptoms，scope: full） ----------
export interface SymptomDiaryDto {
  id?: string;
  patientId?: string;
  /** YYYY-MM-DD，与 patientId 共同构成 upsert 幂等键 */
  date: string;
  painLevel?: number | null;
  diarrheaCount?: number | null;
  bowelCount?: number | null;
  stoolType?: number | string | null;
  bloodyStool?: "none" | "trace" | "obvious" | null;
  bloating?: number | boolean | null;
  fatigue?: number | boolean | null;
  nausea?: number | boolean | null;
  overallFeeling?: "better" | "same" | "worse" | null;
  urgency?: boolean | number | null;
  mucus?: boolean | number | null;
  oralUlcer?: boolean | number | null;
  jointPain?: boolean | number | null;
  sleepHours?: number | null;
  stressLevel?: number | null;
}

// ---------- 用药（/api/v1/medications，scope: full） ----------
export interface MedicationDto {
  id: string;
  patientId?: string;
  drugName: string;
  brandName?: string | null;
  category?: string | null;
  dosage: string;
  frequency: string;
  route: "oral" | "sc" | "iv";
  startDate: string;
  endDate?: string | null;
  status: "active" | "paused" | "stopped";
  reason?: string | null;
  indication?: string | null;
}

export interface CreateMedicationInput {
  drugName: string;
  brandName?: string;
  category?: string;
  dosage: string;
  frequency: string;
  route: "oral" | "sc" | "iv";
  startDate: string;
  endDate?: string;
  status?: "active" | "paused" | "stopped";
  reason?: string;
  indication?: string;
}

/** 剂量/频次调整：服务端关旧开新 */
export interface AdjustMedicationInput {
  dosage?: string;
  frequency?: string;
  reason: string;
  effectiveDate?: string;
}

/** 换药：停旧 + 开新 */
export interface SwitchMedicationInput {
  fromId: string;
  stopReason: string;
  stopDate?: string;
  next: CreateMedicationInput;
}

export interface CreateAdverseEventInput {
  title: string;
  severity?: "mild" | "moderate" | "severe";
  occurredAt?: string;
  notes?: string;
}

export interface AdverseEventDto {
  id?: string;
  medicationId?: string;
  title: string;
  severity?: "mild" | "moderate" | "severe" | null;
  occurredAt?: string | null;
  notes?: string | null;
}

// ---------- 注射（/api/v1/injections，scope: full） ----------
export interface InjectionDto {
  id: string;
  patientId?: string;
  drug: string;
  plannedDate: string;
  actualDate?: string | null;
  phase: "induction" | "maintenance";
  dose: string;
  route: "sc" | "iv";
  weekNumber: number;
  notes?: string | null;
  nextAppointment?: string | null;
  scheduleRule?: string | null;
  deviationDays?: number | null;
  deviationReason?: string | null;
  deviationNote?: string | null;
}

export interface CreateInjectionInput {
  drug: string;
  plannedDate: string;
  phase: "induction" | "maintenance";
  dose: string;
  route: "sc" | "iv";
  weekNumber: number;
  patientId?: string;
  actualDate?: string;
  notes?: string;
}

export interface GenerateScheduleInputDto {
  /** 内置协议 key，见 listInjectionProtocols */
  drugKey: string;
  startDate: string;
  /** 仅生成至该日（含） */
  untilDate?: string;
  notes?: string;
}

export interface CompleteInjectionInput {
  actualDate?: string;
  /** 顺延后续计划默认关闭，需两者同时为 true */
  rescheduleDelay?: boolean;
  rescheduleConfirmed?: boolean;
  deviationReason?: string;
  deviationNote?: string;
}

export interface InjectionProtocolSlotDto {
  week: number;
  route: "sc" | "iv";
  phase: "induction" | "maintenance";
  dose: string;
  label?: string;
}

export interface InjectionProtocolDto {
  drugKey: string;
  drugName: string;
  induction: InjectionProtocolSlotDto[];
  maintenance: {
    startWeek: number;
    intervalWeeks: number;
    route: "sc" | "iv";
    dose: string;
  };
  maintenanceCount?: number;
}

// ---------- 就诊/疫苗/营养/心理记录（scope: full） ----------
export interface EncounterDto {
  id?: string;
  visitDate: string;
  /** 三值编码：outpatient | inpatient | emergency */
  encounterType: string;
  facility?: string;
  department?: string;
  doctor?: string;
  chiefComplaint?: string;
  management?: string;
  admittedAt?: string;
  dischargedAt?: string;
  admissionNo?: string;
  dischargeSummaryPath?: string;
  note?: string;
}

export interface ImmunizationDto {
  id?: string;
  recordDate: string;
  item: string;
  /** 两值编码：vaccine | screening */
  category?: string;
  doseNo?: number | string;
  result?: string;
  note?: string;
}

export interface NutritionRecordDto {
  id?: string;
  recordDate: string;
  weightKg?: number | string;
  heightCm?: number | string;
  /** 服务端按身高体重派生，客户端传值仅作覆盖 */
  bmi?: number | string;
  specialDiet?: string;
  dietStart?: string;
  dietEnd?: string;
  note?: string;
}

export interface PsychCheckDto {
  id?: string;
  checkDate: string;
  /** phq2/gad2 量程 0–6 */
  phq2?: number | string;
  gad2?: number | string;
  /** 量程 0–31 */
  workAffectedDays?: number | string;
  note?: string;
}

// ---------- 端到端密文同步（/api/v1/sync） ----------
export interface PutSnapshotInputDto {
  appUserId?: string;
  dataType: string;
  cipher: string;
  nonce: string;
  mac?: string;
  /** base64 PBKDF2 盐；旧客户端不传则服务端保持 NULL */
  kdfSalt?: string;
  clientUpdatedAt: string;
  /** 本地 version，冲突时取较大者 */
  version?: number;
}

export interface CiphertextDto {
  id?: string;
  appUserId?: string;
  dataType: string;
  cipher: string;
  nonce: string;
  mac?: string | null;
  kdfSalt?: string | null;
  clientUpdatedAt: string;
  version?: string;
}

// ---------- 医生域（/api/v1/doctor、/doctor-grants、/doctor-data） ----------
export interface DoctorRegisterInput {
  name: string;
  email: string;
  password: string;
  hospital?: string;
  licenseNo?: string;
}

export interface DoctorLoginInput {
  email: string;
  password: string;
}

export interface DoctorMeDto {
  id?: string;
  name: string;
  email: string;
  hospital?: string | null;
  licenseNo?: string | null;
}

export interface DoctorGrantCodeDto {
  /** 32 位十六进制授权码 */
  code: string;
  scope: string[];
  expiresAt: string;
  /** 供前端生成二维码：ibders-doctor-grant:<code> */
  qrPayload: string;
}

export interface DoctorGrantDto {
  id: string;
  doctorId?: string;
  patientId: string;
  scope: string[];
  confirmed: boolean;
  expiresAt: string;
  revokedAt?: string | null;
  createdAt?: string;
}

export interface DoctorNoteDto {
  id?: string;
  grantId: string;
  doctorId?: string;
  patientId?: string;
  anchorDate?: string | null;
  content: string;
  createdAt?: string;
}

export interface AuditLogDto {
  id?: string;
  doctorId: string;
  patientId: string;
  /** view=查看授权详情；note=写建议 */
  action: string;
  resourceId?: string | null;
  createdAt: string;
}

export class IbdApiClient {
  readonly baseUrl: string;
  private accessToken: string | null;
  readonly appUserId: string | null;
  private readonly fetchImpl: typeof fetch;
  private _popSigner: PopSigner | null;

  constructor(opts: ApiClientOptions = {}) {
    this.baseUrl = (opts.baseUrl ?? API_BASE).replace(/\/$/, "");
    this.accessToken = opts.accessToken ?? null;
    this.appUserId = opts.appUserId ?? null;
    this.fetchImpl = opts.fetchImpl ?? ((input, init) => fetch(input, init));
    this._popSigner = opts.popSigner ?? null;
  }

  /** 当前注入的 PoP 签名器（只读访问；经 setPopSigner 替换）。 */
  get popSigner(): PopSigner | null {
    return this._popSigner;
  }

  setToken(token: string | null) {
    this.accessToken = token;
  }

  /** 注入 / 清除 PoP 签名器；清除传 null。 */
  setPopSigner(signer: PopSigner | null) {
    this._popSigner = signer;
  }

  private async request<T>(method: string, path: string, body?: unknown): Promise<T> {
    // 请求级 X-PoP：仅在已持有 accessToken 且注入了 popSigner 时动态生成；
    // 每次请求使用全新随机 nonce，签名载荷 `${METHOD}|${pathname}|${nonce}`。
    const popHeaders: Record<string, string> =
      this.accessToken && this._popSigner
        ? await createPopHeader(this._popSigner, method, path)
        : {};
    const res = await this.fetchImpl(`${this.baseUrl}${path}`, {
      method,
      headers: {
        ...(body != null ? { "content-type": "application/json" } : {}),
        ...(this.accessToken ? { authorization: `Bearer ${this.accessToken}` } : {}),
        ...popHeaders,
      },
      body: body != null ? JSON.stringify(body) : undefined,
    });
    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new Error(`${method} ${path} → ${res.status} ${text}`);
    }
    return (await res.json()) as T;
  }

  /** 短时解析会话（单次上传） */
  parseSession(pop?: PopSessionProof): Promise<SessionResponse> {
    return this.request("POST", "/api/v1/auth/parse-session", this.sessionBody(pop));
  }

  /** 短时同步会话 */
  syncSession(pop?: PopSessionProof): Promise<SessionResponse> {
    return this.request("POST", "/api/v1/auth/sync-session", this.sessionBody(pop));
  }

  /** 短时推送会话 */
  pushSession(pop?: PopSessionProof): Promise<SessionResponse> {
    return this.request("POST", "/api/v1/auth/push-session", this.sessionBody(pop));
  }

  /** 短时 Skill 社区会话（匿名发布/评分） */
  communitySession(pop?: PopSessionProof): Promise<SessionResponse> {
    return this.request("POST", "/api/v1/auth/community-session", this.sessionBody(pop));
  }

  /**
   * 手机验证码登录（scope: full）。
   *
   * M-28：管理端食谱内容接口要求 `RequireScope("full", "content")`，而现有的
   * parse/sync/push/community 短会话都不是 full scope，所以 Web 后台走登录拿写权限。
   * 该端点签发的是 full token、**不带 popKeyHash**，因此后续请求不需要 X-PoP
   * （见 services/api/src/auth/jwt-auth.guard.ts 的 popKeyHash 判定）。
   * 开发环境验证码默认 123456（DEV_SMS_CODE）。
   */
  loginWithPhone(input: { phone: string; code: string; deviceId?: string }): Promise<{
    accessToken: string;
    refreshToken: string;
    expiresIn: number;
    tokenType: string;
    user: { id: string; phone: string; status: string };
  }> {
    return this.request("POST", "/api/v1/auth/login", input);
  }

  /** 组装换会话 body：始终带 appUserId；仅当传入 pop 时并入三元组（不传时与旧行为一致）。 */
  private sessionBody(pop?: PopSessionProof): {
    appUserId: string | null;
    devicePubKey?: string;
    popNonce?: string;
    popSignature?: string;
  } {
    return {
      appUserId: this.appUserId,
      ...(pop
        ? {
            devicePubKey: pop.devicePubKey,
            popNonce: pop.popNonce,
            popSignature: pop.popSignature,
          }
        : {}),
    };
  }

  /** T6.1 社区：发布 Skill（服务端脱敏） */
  publishCommunitySkill(skill: unknown): Promise<{
    skillId: string;
    versionId: string;
    version: string;
    created: boolean;
  }> {
    return this.request("POST", "/api/v1/skill-community/skills", { skill });
  }

  searchCommunitySkills(q?: string): Promise<
    Array<{
      id: string;
      hospital: string;
      reportType: string;
      currentVersion: string | null;
      usageCount: number;
      ratingAvg: number | null;
      ratingCount: number;
      composite: number;
    }>
  > {
    const qs = q ? `?q=${encodeURIComponent(q)}` : "";
    return this.request("GET", `/api/v1/skill-community/skills${qs}`);
  }

  communitySkillDetail(id: string): Promise<{
    versions: Array<{
      id: string;
      version: string;
      parentVersion: string | null;
      itemCount: number;
      usageCount: number;
    }>;
  }> {
    return this.request("GET", `/api/v1/skill-community/skills/${id}`);
  }

  communitySkillContent(id: string): Promise<{
    hospital: string;
    reportType: string;
    version: string;
    dateExtraction: { primary: string; fallback?: string };
    items: Array<{
      name: string;
      alias?: string;
      pattern: string;
      multiline?: boolean;
      unit?: string;
      refRange?: [number, number];
    }>;
    parentVersion: string | null;
  }> {
    return this.request("GET", `/api/v1/skill-community/skills/${id}/content`);
  }

  rateCommunitySkill(id: string, input: { score: number; comment?: string }): Promise<unknown> {
    return this.request("POST", `/api/v1/skill-community/skills/${id}/ratings`, {
      score: input.score,
      comment: input.comment,
    });
  }

  presign(input: { filename: string; contentType?: string; expiresInSec?: number }): Promise<{
    objectKey: string;
    uploadUrl: string;
    method: string;
    headers: Record<string, string>;
    expiresAt: string;
    driver: string;
  }> {
    return this.request("POST", "/api/v1/files/presign", input);
  }

  enqueueParse(input: {
    objectKey: string;
    hospitalHint?: string;
    reportType?: string;
  }): Promise<ParseJobDto> {
    return this.request("POST", "/api/v1/parse/jobs", input);
  }

  /** PUT 字节到 presign 返回的 uploadUrl（local HMAC / S3 预签名） */
  async uploadBytes(
    presign: { uploadUrl: string; method: string; headers: Record<string, string> },
    bytes: Uint8Array,
  ): Promise<void> {
    const res = await this.fetchImpl(presign.uploadUrl, {
      method: presign.method || "PUT",
      headers: { ...presign.headers },
      body: bytes as unknown as BodyInit,
    });
    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new Error(`upload failed: ${res.status} ${text}`);
    }
  }

  /** 轮询至 done/failed */
  async waitParseJob(
    id: string,
    opts: { intervalMs?: number; timeoutMs?: number } = {},
  ): Promise<ParseJobDto> {
    const interval = opts.intervalMs ?? 2000;
    const deadline = Date.now() + (opts.timeoutMs ?? 120000);
    for (;;) {
      const job = await this.getParseJob(id);
      if (job.status === "done" || job.status === "failed") return job;
      if (Date.now() > deadline) throw new Error(`parse job ${id} timeout`);
      await new Promise((r) => setTimeout(r, interval));
    }
  }

  getParseJob(id: string): Promise<ParseJobDto> {
    return this.request("GET", `/api/v1/parse/jobs/${id}`);
  }

  /** 用完即删：删除云端 PDF 原件 */
  deleteParseSource(id: string): Promise<{ sourceDeleted: boolean }> {
    return this.request("POST", `/api/v1/parse/jobs/${id}/delete-source`, {});
  }

  confirmParse(
    id: string,
    input: {
      items: LabItemDto[];
      date?: string;
      generateSkill?: boolean;
      deleteSource?: boolean;
    },
  ): Promise<{
    labResultId: string;
    sourceDeleted?: boolean;
  }> {
    return this.request("POST", `/api/v1/parse/jobs/${id}/confirm`, {
      deleteSource: true,
      ...input,
    });
  }

  listLabs(patientId?: string): Promise<unknown[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/labs${q}`);
  }

  // ---------- 症状日记（/api/v1/symptoms，scope: full） ----------
  /** 按日期倒序列出症状日记；省略 patientId 时由服务端解析登录用户归属患者 */
  listSymptoms(patientId?: string): Promise<SymptomDiaryDto[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/symptoms${q}`);
  }

  /** 同日同患者 upsert（服务端按 patientId + date 去重） */
  upsertSymptom(input: SymptomDiaryDto): Promise<SymptomDiaryDto> {
    return this.request("POST", "/api/v1/symptoms", input);
  }

  // ---------- 用药（/api/v1/medications，scope: full） ----------
  listMedications(patientId?: string): Promise<MedicationDto[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/medications${q}`);
  }

  /** 仅在用（status=active） */
  listCurrentMedications(patientId?: string): Promise<MedicationDto[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/medications/current${q}`);
  }

  /** 用药切换链 + 副作用时间线 */
  getMedicationTimeline(patientId?: string): Promise<unknown> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/medications/timeline${q}`);
  }

  getMedication(id: string): Promise<MedicationDto> {
    return this.request("GET", `/api/v1/medications/${id}`);
  }

  createMedication(input: CreateMedicationInput): Promise<MedicationDto> {
    return this.request("POST", "/api/v1/medications", input);
  }

  updateMedication(id: string, input: Partial<CreateMedicationInput>): Promise<MedicationDto> {
    return this.request("PATCH", `/api/v1/medications/${id}`, input);
  }

  /** 剂量/频次调整：服务端关旧开新 */
  adjustMedication(id: string, input: AdjustMedicationInput): Promise<MedicationDto> {
    return this.request("POST", `/api/v1/medications/${id}/adjust`, input);
  }

  pauseMedication(id: string, reason?: string): Promise<MedicationDto> {
    return this.request("POST", `/api/v1/medications/${id}/pause`, { reason });
  }

  resumeMedication(id: string): Promise<MedicationDto> {
    return this.request("POST", `/api/v1/medications/${id}/resume`, {});
  }

  stopMedication(
    id: string,
    body: { reason?: string; endDate?: string } = {},
  ): Promise<MedicationDto> {
    return this.request("POST", `/api/v1/medications/${id}/stop`, body);
  }

  /** 换药：停旧 + 开新 */
  switchMedication(input: SwitchMedicationInput): Promise<MedicationDto> {
    return this.request("POST", "/api/v1/medications/switch", input);
  }

  addAdverseEvent(id: string, input: CreateAdverseEventInput): Promise<AdverseEventDto> {
    return this.request("POST", `/api/v1/medications/${id}/adverse-events`, input);
  }

  listAdverseEvents(id: string): Promise<AdverseEventDto[]> {
    return this.request("GET", `/api/v1/medications/${id}/adverse-events`);
  }

  // ---------- 注射（/api/v1/injections，scope: full） ----------
  listInjections(patientId?: string): Promise<InjectionDto[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/injections${q}`);
  }

  /** 含逾期未打；按 nextAppointment ?? plannedDate 排序 */
  listUpcomingInjections(patientId?: string, withinDays = 30): Promise<InjectionDto[]> {
    const params = new URLSearchParams();
    if (patientId) params.set("patientId", patientId);
    params.set("withinDays", String(withinDays));
    return this.request("GET", `/api/v1/injections/upcoming?${params.toString()}`);
  }

  /** 内置生物制剂协议列表（drugKey 供 generateInjectionSchedule 使用） */
  listInjectionProtocols(): Promise<InjectionProtocolDto[]> {
    return this.request("GET", "/api/v1/injections/protocols");
  }

  /** 按协议生成完整排期；同患者 + drug 已有未完成计划时服务端拒绝 */
  generateInjectionSchedule(input: GenerateScheduleInputDto): Promise<InjectionDto[]> {
    return this.request("POST", "/api/v1/injections/schedule", input);
  }

  createInjection(input: CreateInjectionInput): Promise<InjectionDto> {
    return this.request("POST", "/api/v1/injections", input);
  }

  /** 记录实际注射并算偏差；顺延需 rescheduleDelay + rescheduleConfirmed 同时为 true */
  completeInjection(id: string, body: CompleteInjectionInput = {}): Promise<InjectionDto> {
    return this.request("POST", `/api/v1/injections/${id}/complete`, body);
  }

  // ---------- 就诊 / 疫苗 / 营养 / 心理（scope: full） ----------
  listEncounters(q: { type?: string; from?: string; to?: string } = {}): Promise<EncounterDto[]> {
    const params = new URLSearchParams();
    if (q.type) params.set("type", q.type);
    if (q.from) params.set("from", q.from);
    if (q.to) params.set("to", q.to);
    const qs = params.toString();
    return this.request("GET", `/api/v1/encounters${qs ? `?${qs}` : ""}`);
  }

  createEncounter(input: EncounterDto): Promise<EncounterDto> {
    return this.request("POST", "/api/v1/encounters", input);
  }

  updateEncounter(id: string, input: Partial<EncounterDto>): Promise<EncounterDto> {
    return this.request("PATCH", `/api/v1/encounters/${id}`, input);
  }

  listImmunizations(category?: string): Promise<ImmunizationDto[]> {
    const q = category ? `?category=${encodeURIComponent(category)}` : "";
    return this.request("GET", `/api/v1/immunizations${q}`);
  }

  createImmunization(input: ImmunizationDto): Promise<ImmunizationDto> {
    return this.request("POST", "/api/v1/immunizations", input);
  }

  updateImmunization(id: string, input: Partial<ImmunizationDto>): Promise<ImmunizationDto> {
    return this.request("PATCH", `/api/v1/immunizations/${id}`, input);
  }

  listNutritionRecords(q: { from?: string; to?: string } = {}): Promise<NutritionRecordDto[]> {
    const params = new URLSearchParams();
    if (q.from) params.set("from", q.from);
    if (q.to) params.set("to", q.to);
    const qs = params.toString();
    return this.request("GET", `/api/v1/nutrition-records${qs ? `?${qs}` : ""}`);
  }

  createNutritionRecord(input: NutritionRecordDto): Promise<NutritionRecordDto> {
    return this.request("POST", "/api/v1/nutrition-records", input);
  }

  updateNutritionRecord(
    id: string,
    input: Partial<NutritionRecordDto>,
  ): Promise<NutritionRecordDto> {
    return this.request("PATCH", `/api/v1/nutrition-records/${id}`, input);
  }

  listPsychChecks(): Promise<PsychCheckDto[]> {
    return this.request("GET", "/api/v1/psych-checks");
  }

  createPsychCheck(input: PsychCheckDto): Promise<PsychCheckDto> {
    return this.request("POST", "/api/v1/psych-checks", input);
  }

  updatePsychCheck(id: string, input: Partial<PsychCheckDto>): Promise<PsychCheckDto> {
    return this.request("PATCH", `/api/v1/psych-checks/${id}`, input);
  }

  // ---------- 端到端密文同步（/api/v1/sync，scope: full 或 sync_ciphertext） ----------
  uploadCiphertext(input: PutSnapshotInputDto): Promise<CiphertextDto> {
    return this.request("POST", "/api/v1/sync/ciphertext", input);
  }

  listCiphertexts(appUserId?: string): Promise<CiphertextDto[]> {
    const q = appUserId ? `?appUserId=${encodeURIComponent(appUserId)}` : "";
    return this.request("GET", `/api/v1/sync/ciphertexts${q}`);
  }

  /** 删除指定 appUserId 的全部密文快照 */
  deleteCiphertexts(appUserId?: string): Promise<unknown> {
    const q = appUserId ? `?appUserId=${encodeURIComponent(appUserId)}` : "";
    return this.request("DELETE", `/api/v1/sync/ciphertexts${q}`);
  }

  /** V13-18 检查记录列表（按日期倒序） */
  listExams(patientId?: string): Promise<ExamDto[]> {
    const q = patientId ? `?patientId=${encodeURIComponent(patientId)}` : "";
    return this.request("GET", `/api/v1/exams${q}`);
  }

  /**
   * V13-18 新建检查记录（幂等）。
   * 同一患者 + clientRecordKey（exam|日期|typeCode）重复提交时返回已有行，
   * `duplicate: true`，不新增、不覆盖。
   */
  createExam(input: ExamDto): Promise<ExamDto> {
    return this.request("POST", "/api/v1/exams", input);
  }

  // ---------- 医生域（/api/v1/doctor、/doctor-grants、/doctor-data） ----------
  /** 公开注册；同 IP 10 次/分钟限流 */
  doctorRegister(input: DoctorRegisterInput): Promise<DoctorMeDto> {
    return this.request("POST", "/api/v1/doctor/register", input);
  }

  /** 公开登录；同 IP 10 次/分钟限流 */
  doctorLogin(input: DoctorLoginInput): Promise<{ accessToken: string; doctorId?: string }> {
    return this.request("POST", "/api/v1/doctor/login", input);
  }

  /** 当前医生资料（不回传 passwordHash）；需 scope: doctor */
  doctorMe(): Promise<DoctorMeDto | null> {
    return this.request("GET", "/api/v1/doctor/me");
  }

  /** 生成授权码（32 位 hex + 二维码 payload）；同 doctor 10 次/分钟限流 */
  createDoctorGrantCode(input: {
    scope: string[];
    ttlHours?: number;
  }): Promise<DoctorGrantCodeDto> {
    return this.request("POST", "/api/v1/doctor-grants/code", input);
  }

  /** 患者确认授权码（绑定 patient + 可选 DEK 再包裹） */
  confirmDoctorGrant(input: {
    code: string;
    wrappedDek?: string;
    scope?: string[];
  }): Promise<DoctorGrantDto> {
    return this.request("POST", "/api/v1/doctor-grants/confirm", input);
  }

  /** 患者：我的授权列表 */
  listDoctorGrants(): Promise<DoctorGrantDto[]> {
    return this.request("GET", "/api/v1/doctor-grants/mine");
  }

  /** 医生：授权详情（服务端同时写入 action=view 审计） */
  getDoctorGrantDetail(grantId: string): Promise<unknown> {
    return this.request("GET", `/api/v1/doctor-data/grants/${grantId}`);
  }

  /** 医生：给授权患者写随访建议（服务端写入 action=note 审计） */
  addDoctorNote(
    grantId: string,
    input: { content: string; anchorDate?: string },
  ): Promise<DoctorNoteDto> {
    return this.request("POST", `/api/v1/doctor-data/grants/${grantId}/notes`, input);
  }

  /** 医生：该授权下的历史建议 */
  listDoctorNotes(grantId: string): Promise<DoctorNoteDto[]> {
    return this.request("GET", `/api/v1/doctor-data/grants/${grantId}/notes`);
  }

  /** 患者：收回授权 */
  revokeDoctorGrant(grantId: string): Promise<DoctorGrantDto> {
    return this.request("POST", `/api/v1/doctor-grants/${grantId}/revoke`, {});
  }

  // ---------- M-28 食谱内容管理（/api/v1/recipe-content，scope: full 或 content） ----------
  // 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §4.2。
  // 返回的是**线上宽松形状**（见 ./recipe-content.ts），领域形状归一在调用方做。

  /** 食谱列表（分页 + status 筛选 + 关键词 q）。 */
  recipeContentListRecipes(params: RecipeContentListParams = {}): Promise<RecipeContentEnvelope> {
    return this.request(
      "GET",
      `${RECIPE_CONTENT_API_PREFIX}/recipes${recipeContentQuery({ ...params })}`,
    );
  }

  /** 食谱详情。 */
  recipeContentGetRecipe(id: string): Promise<RecipeContentRecipeWire> {
    return this.request("GET", `${RECIPE_CONTENT_API_PREFIX}/recipes/${encodeURIComponent(id)}`);
  }

  /**
   * 新增食谱（服务端分配 content_id，落为 draft）。
   * body 直接是 payload（服务端也接受 {payload}，这里用更直白的形式）。
   */
  recipeContentCreateRecipe(payload: unknown): Promise<RecipeContentRecipeWire> {
    return this.request("POST", `${RECIPE_CONTENT_API_PREFIX}/recipes`, payload);
  }

  /**
   * 更新食谱（payload 整体替换）。
   *
   * **status 必须放在 payload 对象内部**：服务端的 updateRecipe 只从 payload 上读
   * `payload.status`（顶层 status 会被忽略），所以这里合并进去再发。
   */
  recipeContentUpdateRecipe(
    id: string,
    input: { payload: unknown; status?: string },
  ): Promise<RecipeContentRecipeWire> {
    const body =
      input.status === undefined
        ? { payload: input.payload }
        : { payload: { ...(input.payload as Record<string, unknown>), status: input.status } };
    return this.request(
      "PUT",
      `${RECIPE_CONTENT_API_PREFIX}/recipes/${encodeURIComponent(id)}`,
      body,
    );
  }

  /**
   * 删除食谱。已被发布版本引用过时服务端改为 archived（返回 archived=true），
   * 否则物理删除（deleted=true）——调用方要按这两个字段区分提示。
   */
  recipeContentDeleteRecipe(id: string): Promise<RecipeContentDeleteWire> {
    return this.request(
      "DELETE",
      `${RECIPE_CONTENT_API_PREFIX}/recipes/${encodeURIComponent(id)}`,
    );
  }

  /** 标签字典（含分类）。 */
  recipeContentLabels(): Promise<RecipeContentLabelDictWire> {
    return this.request("GET", `${RECIPE_CONTENT_API_PREFIX}/labels`);
  }

  /** 整体替换标签字典（含分类，服务端事务）。 */
  recipeContentSaveLabels(dict: {
    categories: unknown[];
    labels: unknown[];
  }): Promise<RecipeContentLabelDictWire> {
    return this.request("PUT", `${RECIPE_CONTENT_API_PREFIX}/labels`, dict);
  }

  /** 营养字典（返回 {items}）。 */
  recipeContentNutrients(): Promise<RecipeContentEnvelope> {
    return this.request("GET", `${RECIPE_CONTENT_API_PREFIX}/nutrients`);
  }

  /** 整体替换营养字典（服务端事务）；per 是写入 nutrients_zh.json 的「每份」文案。 */
  recipeContentSaveNutrients(items: unknown[], per?: string): Promise<RecipeContentEnvelope> {
    return this.request("PUT", `${RECIPE_CONTENT_API_PREFIX}/nutrients`, {
      items,
      ...(per === undefined ? {} : { per }),
    });
  }

  /** 发布新版本（快照当前全部 published 食谱）。 */
  recipeContentPublishRelease(
    input: RecipeContentPublishInput = {},
  ): Promise<RecipeContentReleaseWire> {
    return this.request("POST", `${RECIPE_CONTENT_API_PREFIX}/releases`, input);
  }

  /** 版本列表（不含 pack 正文；返回 {items}）。 */
  recipeContentReleases(): Promise<RecipeContentEnvelope> {
    return this.request("GET", `${RECIPE_CONTENT_API_PREFIX}/releases`);
  }

  /**
   * 当前发布版本的 manifest（**公开端点**，App 也用它做同步比对）。
   * 从未发布过 → 服务端 404 no_release，这是正常状态（App 回退内置种子），返回 null。
   */
  async recipeContentPackManifest(): Promise<Record<string, unknown> | null> {
    try {
      return await this.request<Record<string, unknown>>(
        "GET",
        `${RECIPE_CONTENT_API_PREFIX}/pack/manifest`,
      );
    } catch (e) {
      if (e instanceof Error && /\b404\b/.test(e.message)) return null;
      throw e;
    }
  }

  /** 导出当前工作集（recipes / categories / labels / nutrients），可直接喂回 import。 */
  recipeContentExport(): Promise<RecipeContentEnvelope> {
    return this.request("GET", `${RECIPE_CONTENT_API_PREFIX}/export`);
  }

  /**
   * 导入工作集（mode=replace|merge，服务端事务）。
   * body 与 export 的返回同形，只是多一个 mode；**categories 必须一起给**，
   * 否则服务端不会替换标签字典。
   */
  recipeContentImport(input: {
    mode: "replace" | "merge";
    recipes?: unknown[];
    categories?: unknown[];
    labels?: unknown[];
    nutrients?: unknown[];
  }): Promise<RecipeContentImportResultWire> {
    return this.request("POST", `${RECIPE_CONTENT_API_PREFIX}/import`, input);
  }

  /** 投稿列表（分页 + status 筛选）。 */
  recipeContentSubmissions(
    params: { status?: string; page?: number; pageSize?: number } = {},
  ): Promise<RecipeContentEnvelope> {
    return this.request(
      "GET",
      `${RECIPE_CONTENT_API_PREFIX}/submissions${recipeContentQuery({ ...params })}`,
    );
  }

  /**
   * 审核投稿：approve 落为内容行（publish=true 时同时发布新版本）/ reject 必须带 note。
   */
  recipeContentReviewSubmission(
    id: string,
    input: { action: "approve" | "reject"; note?: string; publish?: boolean },
  ): Promise<RecipeContentReviewWire> {
    return this.request(
      "POST",
      `${RECIPE_CONTENT_API_PREFIX}/submissions/${encodeURIComponent(id)}/review`,
      input,
    );
  }
}

export function createClient(opts?: ApiClientOptions) {
  return new IbdApiClient(opts);
}
