/**
 * R14-16：检查/影像报告文本解析规则（服务端）。
 *
 * 口径与 App `apps/mobile/lib/core/exam/exam_parse.dart`（V13-27）与
 * `activity_score.dart`（V13-12）逐条同源，便于双端结果一致：
 *   ① 类型只认标题行，六值枚举（§2.1.4）；
 *   ② 日期五层优先级「检查日期 > 报告日期 > 报告时间 > 样本号/超声号 > 文件名」，
 *      命中即止并记录来源，非法日期（2024-02-30）不采信、继续下一层；
 *   ③ 机构/所见/结论/评分一律原文摘录，不改写；
 *   ④ 同一报告单多项目合并 1 条（备注列项目名），不同日期/部位才分条；
 *   ⑤ 日期或关键结论缺失 → 由调用方入待核对队列，不静默写入。
 *
 * 本文件只做「文本 → 结构化草稿」，不碰数据库、不做 OCR。
 */

/** 六值类型编码，顺序与 App ExamType、服务端 EXAM_TYPE_CODES 一致。 */
export const EXAM_TYPE_CODES = [
  "colonoscopy",
  "mri_enterography",
  "cte",
  "pathology",
  "ultrasound",
  "other",
] as const;

export type ExamDateSourceCode =
  | "exam_date"
  | "report_date"
  | "report_time"
  | "sample_no"
  | "filename";

export const EXAM_DATE_SOURCES: readonly ExamDateSourceCode[] = [
  "exam_date",
  "report_date",
  "report_time",
  "sample_no",
  "filename",
];

/** 五层优先级的中文标签，与 App `examDateSourceLabel` 一致。 */
export const EXAM_DATE_SOURCE_LABELS: Record<ExamDateSourceCode, string> = {
  exam_date: "检查日期",
  report_date: "报告日期",
  report_time: "报告时间",
  sample_no: "样本号/超声号",
  filename: "文件名",
};

export interface ExamDateHit {
  /** `YYYY-MM-DD`，与 exams.date 口径一致。 */
  date: string;
  source: ExamDateSourceCode;
  /** 命中的原文片段（留档用）。 */
  matched: string;
}

export interface ExamScoreDraft {
  /** SES-CD | IBUS-SAS | Limberg | OTHER */
  scoreType: string;
  scoreValue: number | null;
  scoreRaw: string;
}

export interface ExamParseDraft {
  /** 报告原名称（取正文标题行），只做留档，不参与去重。 */
  title: string;
  type: string;
  typeCode: string;
  dateIso: string | null;
  dateSource: ExamDateSourceCode | null;
  institution: string | null;
  bodyPart: string | null;
  /** 关键结论原文摘录（不改写）；缺失时进待核对队列。 */
  findings: string | null;
  diagnosis: string | null;
  scoreType: string | null;
  scoreValue: number | null;
  scoreRaw: string | null;
  /** 同一报告单里的检查项目名（合并 1 条时写进备注）。 */
  projects: string[];
}

const EXAM_DATE_RE =
  /检查日期\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})/;
const REPORT_DATE_RE =
  /报告日期\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})/;
const REPORT_TIME_RE =
  /报告时间\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})/;
const SAMPLE_NO_DATE_RE = /(?<!\d)(20\d{6})(?=[Gg]\d+)/;
const SAMPLE_NO_LABEL_RE =
  /(?:样本号|标本号|条码号|超声号|检查号|编号)[^\d]{0,8}(20\d{6})/;
const FILE_NAME_DATE_RE =
  /(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})/;
const FILE_NAME_COMPACT_RE = /(?<!\d)(20\d{2})(\d{2})(\d{2})(?!\d)/;

const SES_CD_RE = /SES\s*-?\s*CD[^0-9]{0,16}([0-9]+(?:\.[0-9]+)?)/i;
const IBUS_SAS_RE = /IBUS\s*-?\s*SAS[^0-9]{0,20}([0-9]+(?:\.[0-9]+)?)/i;
const LIMBERG_RE = /Limberg\s*[:：]?\s*([0-4]|[IViv]{1,4})/;

const FIELD_LABEL_RE =
  /^(?:检查|报告|标本|超声|影像)?(?:日期|时间|所见|结论|诊断|意见|印象|名称|部位|项目|机构|医院|单位|提示|号|结果)\s*[:：]/;
const LABEL_LINE_PREFIXES = [
  "检查日期",
  "报告日期",
  "报告时间",
  "检查项目",
  "项目名称",
  "检查机构",
  "医疗机构",
  "部位",
  "所见",
  "结论",
  "诊断",
  "印象",
];

/** 与 App `inferExamTypeCode` 同义的粗粒度推断（中文关键词 → 六值编码）。 */
export function inferExamTypeCode(text: string | null | undefined): string {
  const value = (text ?? "").replace(/[\s-]/g, "").toLowerCase();
  if (!value) return "other";
  if (value.includes("肠镜") || value.includes("结肠镜")) return "colonoscopy";
  // CTE 必须先于 MRI 判定：「CT小肠造影」同时命中两者。
  if (value.includes("cte") || value.includes("ct小肠造影")) return "cte";
  if (value.includes("mri") || value.includes("磁共振")) return "mri_enterography";
  if (value.includes("病理")) return "pathology";
  if (value.includes("超声") || value.includes("彩超")) return "ultrasound";
  return "other";
}

export function examDateSourceLabel(code: ExamDateSourceCode | null): string {
  if (!code) return "未识别";
  return EXAM_DATE_SOURCE_LABELS[code] ?? "未识别";
}

/** 校验真实存在的日期（拒绝 2024-02-30 这类「数字合法但日期不存在」）。 */
function validDate(y: number, m: number, d: number): string | null {
  if (!Number.isFinite(y) || !Number.isFinite(m) || !Number.isFinite(d)) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  if (y < 1990 || y > 2100) return null;
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== m - 1 || dt.getUTCDate() !== d) {
    return null;
  }
  const mm = String(m).padStart(2, "0");
  const dd = String(d).padStart(2, "0");
  return `${y}-${mm}-${dd}`;
}

function dateFromGroups(m: RegExpMatchArray | null): string | null {
  if (!m) return null;
  return validDate(Number(m[1]), Number(m[2]), Number(m[3]));
}

function dateFromDigits(eight: string): string | null {
  if (eight.length !== 8) return null;
  return validDate(
    Number(eight.slice(0, 4)),
    Number(eight.slice(4, 6)),
    Number(eight.slice(6, 8)),
  );
}

/** 按五层优先级从报告正文 + 文件名提取日期；都没命中返回 null。 */
export function extractExamDate(input: {
  text?: string | null;
  fileName?: string | null;
}): ExamDateHit | null {
  const body = (input.text ?? "").trim();

  const exam = EXAM_DATE_RE.exec(body);
  const byExam = dateFromGroups(exam);
  if (byExam) {
    return { date: byExam, source: "exam_date", matched: exam![0] };
  }

  const report = REPORT_DATE_RE.exec(body);
  const byReport = dateFromGroups(report);
  if (byReport) {
    return { date: byReport, source: "report_date", matched: report![0] };
  }

  // 报告时间只取日期，忽略时分。
  const time = REPORT_TIME_RE.exec(body);
  const byTime = dateFromGroups(time);
  if (byTime) {
    return { date: byTime, source: "report_time", matched: time![0] };
  }

  const sample = SAMPLE_NO_DATE_RE.exec(body);
  if (sample) {
    const d = dateFromDigits(sample[1]);
    if (d) return { date: d, source: "sample_no", matched: sample[0] };
  }
  const labelled = SAMPLE_NO_LABEL_RE.exec(body);
  if (labelled) {
    const d = dateFromDigits(labelled[1]);
    if (d) return { date: d, source: "sample_no", matched: labelled[0] };
  }

  const name = (input.fileName ?? "").trim();
  if (!name) return null;
  const file = FILE_NAME_DATE_RE.exec(name);
  const byFile = dateFromGroups(file);
  if (byFile) return { date: byFile, source: "filename", matched: file![0] };
  // 无分隔符的 8 位日期（20240307肠镜报告.txt）兜底。
  const compact = FILE_NAME_COMPACT_RE.exec(name);
  const byCompact = dateFromGroups(compact);
  if (!byCompact) return null;
  return { date: byCompact, source: "filename", matched: compact![0] };
}

/** 按原文关键词推断评分类型（旧数据/未选类型时用）。 */
export function inferScoreType(
  raw: string | null | undefined,
  findings: string | null | undefined,
): string {
  const text = `${raw ?? ""} ${findings ?? ""}`;
  if (SES_CD_RE.test(text)) return "SES-CD";
  if (IBUS_SAS_RE.test(text)) return "IBUS-SAS";
  if (LIMBERG_RE.test(text)) return "Limberg";
  return "OTHER";
}

/** 原文数值化；无法数值化（如「Limberg III」）时返回 null，原文仍保留。 */
export function scoreValueFromRaw(
  type: string,
  raw: string | null | undefined,
): number | null {
  if (!raw) return null;
  const m =
    type === "SES-CD"
      ? SES_CD_RE.exec(raw)
      : type === "IBUS-SAS"
        ? IBUS_SAS_RE.exec(raw)
        : LIMBERG_RE.exec(raw);
  if (!m) return null;
  const digits = m[1] ?? "";
  const n = Number(digits);
  return Number.isFinite(n) ? n : null;
}

function extractScore(body: string, findings: string | null): ExamScoreDraft | null {
  const type = inferScoreType(body, findings);
  if (type === "OTHER") return null;
  const re =
    type === "SES-CD"
      ? SES_CD_RE
      : type === "IBUS-SAS"
        ? IBUS_SAS_RE
        : LIMBERG_RE;
  const m = re.exec(body);
  if (!m) return null;
  const raw = m[0].trim();
  return { scoreType: type, scoreValue: scoreValueFromRaw(type, raw), scoreRaw: raw };
}

function isLabelLine(line: string): boolean {
  if (LABEL_LINE_PREFIXES.some((l) => line.startsWith(l))) return true;
  // 「检查所见：…」「报告时间：…」这类带冒号的字段行，起始词比 prefixes 更全，
  // 不认出来的话会被当成报告标题。
  return FIELD_LABEL_RE.test(line);
}

function clip(text: string, max: number): string {
  const t = text.trim();
  return t.length <= max ? t : `${t.slice(0, max)}…`;
}

/** 取「标签：值」形式的值；标签后没有值就顺延下一行（最多看 3 行）。 */
function labeledValue(lines: string[], labels: string[]): string | null {
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    for (const label of labels) {
      const idx = line.indexOf(label);
      if (idx < 0) continue;
      const rest = line.slice(idx + label.length).replace(/^[:：\-—]+/, "").trim();
      if (rest) return clip(rest, 300);
      for (let j = i + 1; j < lines.length && j <= i + 3; j += 1) {
        const next = lines[j];
        if (isLabelLine(next)) continue;
        return clip(next, 300);
      }
    }
  }
  return null;
}

/** 单行是否像机构名；像则返回该行（截断到 40 字）。 */
function institutionLine(line: string): string | null {
  if (line.length > 40) return null;
  if (!/医院|诊所|医疗|中心|卫生院|门诊部/.test(line)) return null;
  if (isLabelLine(line)) return null;
  return clip(line, 40);
}

function institution(lines: string[]): string | null {
  for (const line of lines.slice(0, 6)) {
    const hit = institutionLine(line);
    if (hit) return hit;
  }
  return null;
}

/**
 * 报告标题行：前 6 行里第一条「像标题」且不是字段行、不是机构名的行。
 *
 * 首行常常是机构名，直接拿首行判类型会全部落 other；而「检查项目：肠镜」
 * 这类字段行又不能让项目名冒充报告类型。
 */
function reportTitleLine(lines: string[]): string | null {
  for (const line of lines.slice(0, 6)) {
    if (isLabelLine(line)) continue;
    if (institutionLine(line)) continue;
    if (!/检查|报告|镜|超声|造影|病理|影像|所见/.test(line)) continue;
    return line;
  }
  return null;
}

function projectsOf(body: string, title: string): string[] {
  const out: string[] = [];
  const labelled = /^(?:检查项目|项目名称|项目|检查名称)\s*[:：]?\s*(.+)$/;
  for (const raw of body.split("\n")) {
    const line = raw.trim();
    const m = labelled.exec(line);
    if (!m) continue;
    for (const part of m[1].split(/[、,，/;；]/)) {
      const p = part.trim();
      if (!p || p.length > 30 || out.includes(p)) continue;
      out.push(p);
    }
  }
  if (out.length) return out;
  // 标题并列多个项目（如「肠镜+病理检查报告」）也按项目留档。
  const parts: string[] = [];
  for (const part of title.split(/[+＋、,，/]/)) {
    const p = part.replace(/(?:检查|报告|所见)+$/, "").trim();
    if (p.length < 2 || p.length > 12 || parts.includes(p)) continue;
    parts.push(p);
  }
  return parts.length >= 2 ? parts : [];
}

function emptyDraft(): ExamParseDraft {
  return {
    title: "",
    type: "",
    typeCode: "other",
    dateIso: null,
    dateSource: null,
    institution: null,
    bodyPart: null,
    findings: null,
    diagnosis: null,
    scoreType: null,
    scoreValue: null,
    scoreRaw: null,
    projects: [],
  };
}

/** 解析一份检查报告正文（PRD §2.1.5 第 2–4 步）。 */
export function parseExamReport(input: {
  text: string;
  fileName?: string | null;
  titleHint?: string | null;
}): ExamParseDraft {
  const body = (input.text ?? "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  const lines = body
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l.length > 0);
  if (!lines.length) return emptyDraft();

  const titleLine = reportTitleLine(lines) ?? (input.titleHint ?? "").trim();
  const title = clip(titleLine || lines[0], 60);
  const typeCode = titleLine ? inferExamTypeCode(titleLine) : "other";
  const date = extractExamDate({ text: body, fileName: input.fileName });
  const findings = labeledValue(lines, [
    "检查所见",
    "内镜所见",
    "超声所见",
    "影像所见",
    "所见",
    "检查结论",
    "结论",
    "诊断意见",
    "印象",
    "提示",
  ]);
  const score = extractScore(body, findings);

  return {
    title,
    type: title,
    typeCode,
    dateIso: date?.date ?? null,
    dateSource: date?.source ?? null,
    institution: institution(lines),
    bodyPart: labeledValue(lines, ["部位", "检查部位"]),
    findings,
    // 诊断/结论是两段：检查所见里没有结论时，结论段仍要留档。
    diagnosis: labeledValue(lines, ["诊断", "病理诊断", "检查结论", "结论"]),
    scoreType: score?.scoreType ?? null,
    scoreValue: score?.scoreValue ?? null,
    scoreRaw: score?.scoreRaw ?? null,
    projects: projectsOf(body, title),
  };
}

function reportHeaderOffsets(body: string): number[] {
  const offsets: number[] = [];
  const re = /(检查日期|报告日期|报告时间)\s*[:：]/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(body)) !== null) {
    const lineStart = body.lastIndexOf("\n", m.index) + 1;
    if (!offsets.length || lineStart !== offsets[offsets.length - 1]) offsets.push(lineStart);
  }
  return offsets;
}

/** 合并同一日期、同一六值类型、同一部位的片段（§2.1.4：共用同一段所见）。 */
export function mergeExamParseDrafts(drafts: ExamParseDraft[]): ExamParseDraft[] {
  const out: ExamParseDraft[] = [];
  for (const draft of drafts) {
    const idx = out.findIndex(
      (e) =>
        e.dateIso === draft.dateIso &&
        e.typeCode === draft.typeCode &&
        (e.bodyPart ?? "") === (draft.bodyPart ?? ""),
    );
    if (idx < 0) {
      out.push({ ...draft, projects: [...draft.projects] });
      continue;
    }
    const prev = out[idx];
    const mergedProjects = [...prev.projects];
    for (const p of draft.projects) {
      if (!mergedProjects.includes(p)) mergedProjects.push(p);
    }
    out[idx] = {
      title: prev.title || draft.title,
      type: prev.type || draft.type,
      typeCode: prev.typeCode,
      dateIso: prev.dateIso ?? draft.dateIso,
      dateSource: prev.dateSource ?? draft.dateSource,
      institution: prev.institution ?? draft.institution,
      bodyPart: prev.bodyPart ?? draft.bodyPart,
      findings: prev.findings ?? draft.findings,
      diagnosis: prev.diagnosis ?? draft.diagnosis,
      scoreType: prev.scoreType ?? draft.scoreType,
      scoreValue: prev.scoreValue ?? draft.scoreValue,
      scoreRaw: prev.scoreRaw ?? draft.scoreRaw,
      projects: mergedProjects,
    };
  }
  return out;
}

/**
 * 一份正文里含多份报告时按「报告头」切块，再按 §2.1.4 合并/分条。
 *
 * 报告头只认三种标签行（检查日期/报告日期/报告时间）；只有一处时不切块。
 */
export function splitExamReports(text: string, fileName?: string | null): ExamParseDraft[] {
  const body = (text ?? "").replace(/\r\n/g, "\n");
  const headers = reportHeaderOffsets(body);
  if (headers.length <= 1) {
    return mergeExamParseDrafts([parseExamReport({ text: body, fileName })]);
  }
  // 切块从报告头开始，标题/机构落在第一块之前，先取出来当提示。
  const prefixLines = body
    .slice(0, headers[0])
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l.length > 0);
  const hint = reportTitleLine(prefixLines);
  const drafts: ExamParseDraft[] = [];
  for (let i = 0; i < headers.length; i += 1) {
    const start = headers[i];
    const end = i + 1 < headers.length ? headers[i + 1] : body.length;
    const block = body.slice(start, end).trim();
    if (!block) continue;
    drafts.push(parseExamReport({ text: block, fileName, titleHint: hint }));
  }
  return mergeExamParseDrafts(drafts);
}

/** 检查写入要求「日期 + 关键结论」两项齐全；类型恒有值（未知归 other）。 */
export function missingExamFields(draft: ExamParseDraft): string[] {
  const missing: string[] = [];
  if (!draft.dateIso) missing.push("日期");
  if (!(draft.findings ?? "").trim()) missing.push("关键结论");
  return missing;
}

/** 备注：列出同一报告单的全部项目名（PRD §2.1.4）。 */
export function draftNote(draft: ExamParseDraft): string | null {
  return draft.projects.length ? `包含项目：${draft.projects.join("、")}` : null;
}

export function draftSummary(draft: ExamParseDraft): string {
  const parts = [draft.dateIso ?? "未识别", draft.type || "未识别类型"];
  if ((draft.bodyPart ?? "").trim()) parts.push((draft.bodyPart ?? "").trim());
  const missing = missingExamFields(draft);
  if (missing.length) parts.push(`缺 ${missing.join("、")}`);
  return parts.join(" · ");
}
