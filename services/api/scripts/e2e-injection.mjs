/**
 * 注射排期 + 到期提醒 E2E。
 * 用法: node scripts/e2e-injection.mjs
 *
 * V13-35：complete 的 rescheduleDelay 默认关闭（不顺延），开启需二次确认。
 */
const base = process.env.IBD_API_BASE ?? "http://127.0.0.1:3000";
const DEV_CODE = process.env.DEV_SMS_CODE ?? "123456";

async function req(method, path, { body, token } = {}) {
  const res = await fetch(base + path, {
    method,
    headers: {
      ...(body ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = text;
  }
  if (!res.ok) throw new Error(`${method} ${path} -> ${res.status} ${text}`);
  return json;
}

const steps = [];
const phone = `139${String(Date.now()).slice(-8)}`;
const tokens = await req("POST", "/api/v1/auth/login", {
  body: { phone, code: DEV_CODE, deviceId: "inj-e2e" },
});
const access = tokens.accessToken;
steps.push({ step: "login", userId: tokens.user.id });

// 协议列表（诱导/维持双频率）
const protocols = await req("GET", "/api/v1/injections/protocols", {
  token: access,
});
steps.push({ step: "protocols", keys: protocols.map((p) => p.drugKey) });

// 默认提醒规则 leadDays=3
await req("POST", "/api/v1/reminders", {
  token: access,
  body: { kind: "injection", leadDays: 3, enabled: true },
});

// 以「今天 - 1 天」为 start，保证 W0 已到期
const start = new Date(Date.now() - 1 * 86400000).toISOString().slice(0, 10);
const schedule = await req("POST", "/api/v1/injections/schedule", {
  token: access,
  body: { drugKey: "skyrizi", startDate: start },
});
steps.push({
  step: "schedule",
  drug: schedule.drug,
  count: schedule.count,
  first: schedule.injections[0]?.plannedDate,
  phases: [...new Set(schedule.injections.map((i) => i.phase))],
});
if (schedule.count < 4) throw new Error("schedule too short");

// upcoming
const upcoming = await req("GET", "/api/v1/injections/upcoming?withinDays=14", {
  token: access,
});
steps.push({ step: "upcoming", count: upcoming.length });

// due reminders（含今天/3 天内）
const due = await req("GET", "/api/v1/reminders/due", { token: access });
steps.push({
  step: "due",
  count: due.length,
  sample: due[0]?.message,
});
if (!due.length) throw new Error("expected due injection reminders");

// 回归：默认不顺延。完成第一针，晚 5 天，后续计划日期必须一字不动。
const first = upcoming[0] ?? schedule.injections[0];
const late = new Date(new Date(`${first.plannedDate}T00:00:00Z`).getTime() + 5 * 86400000)
  .toISOString()
  .slice(0, 10);
const originalSecond = schedule.injections[1].plannedDate;
const done = await req("POST", `/api/v1/injections/${first.id}/complete`, {
  token: access,
  body: { actualDate: late },
});
steps.push({
  step: "complete_default_no_shift",
  deviationDays: done.deviationDays,
  shifted: done.shifted,
  actualDate: done.injection.actualDate,
  baselineDate: done.baselineDate,
});
if (done.deviationDays !== 5) {
  throw new Error(`expected deviation 5, got ${done.deviationDays}`);
}
if (done.shifted !== 0) {
  throw new Error(`reschedule must be off by default, shifted=${done.shifted}`);
}

const afterDefault = await req("GET", "/api/v1/injections", { token: access });
const nextAfterDefault = afterDefault.find((i) => !i.actualDate);
if (!nextAfterDefault || nextAfterDefault.plannedDate !== originalSecond) {
  throw new Error(
    `default complete must not shift the next plan: ${nextAfterDefault?.plannedDate} vs ${originalSecond}`,
  );
}

// 未二次确认就要求顺延 → 400，且不得改动任何日期。
let rejected = null;
try {
  await req("POST", `/api/v1/injections/${nextAfterDefault.id}/complete`, {
    token: access,
    body: { actualDate: nextAfterDefault.plannedDate, rescheduleDelay: true },
  });
} catch (err) {
  rejected = String(err.message);
}
if (!rejected || !rejected.includes("rescheduleConfirmed")) {
  throw new Error(`expected reschedule confirmation error, got ${rejected}`);
}
steps.push({ step: "unconfirmed_reschedule_rejected", message: rejected });

// 显式二次确认后顺延 3 天：后续计划平移，且提示「不改医嘱」。
const later = new Date(
  new Date(`${nextAfterDefault.plannedDate}T00:00:00Z`).getTime() + 3 * 86400000,
)
  .toISOString()
  .slice(0, 10);
const doneShift = await req("POST", `/api/v1/injections/${nextAfterDefault.id}/complete`, {
  token: access,
  body: {
    actualDate: later,
    rescheduleDelay: true,
    rescheduleConfirmed: true,
    deviationReason: "appointment_conflict",
    deviationNote: "门诊改到下周，按医生安排顺延",
  },
});
steps.push({
  step: "confirmed_shift",
  deviationDays: doneShift.deviationDays,
  shifted: doneShift.shifted,
  note: doneShift.note,
  deviationReason: doneShift.injection.deviationReason,
});
if (doneShift.shifted < 1) throw new Error("expected shift after confirmation");
if (!doneShift.note.includes("医嘱")) {
  throw new Error("shift note must state that the doctor order is untouched");
}

console.log(JSON.stringify({ ok: true, steps }, null, 2));
