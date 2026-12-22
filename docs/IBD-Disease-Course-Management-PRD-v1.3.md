# IBD Disease-Course Management Program — Product Requirements Document (PRD)

> Designed based on real-world disease-course management experience of a Crohn's disease patient

---

> **Document version: V1.3 (Skill v1.4.1 alignment revision, revision date 2026-11-02)**
> This version builds on V1.2 (the P0 reconciliation revision). Against the personal disease-course management Skill **v1.4.1** (Crohn's disease lab record management), it corrects medical-standard wording, fills in capabilities that the Skill side has already validated but the PRD did not cover, and explicitly separates three fact tiers: "Skill side validated / App and server implemented / target design". The V1.0–V1.2 originals are retained: V1.0 is [IBD病程管理程序PRD.md](IBD病程管理程序PRD.md), V1.1 is [IBD病程管理程序PRD-v1.1.md](IBD病程管理程序PRD-v1.1.md), V1.2 is [IBD病程管理程序PRD-v1.2.md](IBD病程管理程序PRD-v1.2.md); the comparison analysis is in [IBD-PRD-Skill对照分析-v1.4.1-vs-v1.2.md](IBD-PRD-Skill对照分析-v1.4.1-vs-v1.2.md), the evidence volumes are in [docs/audit-evidence/](audit-evidence/), and the P1 schedule is in [PRD-v1.3-工作清单.md](PRD-v1.3-工作清单.md).
>
> **Implementation status legend**: ✅ App/server implemented ｜ ⚠️ Partially implemented / weaker than designed ｜ 🧩 Skill side validated, product not yet implemented ｜ ❌ Not implemented (planned / explicitly not doing) ｜ ➕ Implementation exceeds what this document describes.
>
> **V1.3 three hard constraints**: ① First distinguish "Skill side validated" from "App implemented" before discussing status; ② Medical thresholds must carry a source label (report reference range / guideline threshold / literature classification) and must not be mixed; ③ Only record, only remind, only describe trends — no diagnostic conclusions, no treatment advice, and no automatic rewriting of doctor's orders (see §1.5).

---

## 1. Product Overview

### 1.1 Product Name
**IBDers** — Disease-Course Self-Management Platform for IBD Patients

### 1.2 Product Positioning
A **disease-course recording and self-management tool** for patients with inflammatory bowel disease (IBD, including Crohn's disease and ulcerative colitis). It helps patients systematically manage laboratory data, medication records, examination images, injection schedules, and other full-course disease information, supporting doctor-patient communication and treatment decisions.

### 1.3 Target Users
- **Core users**: Patients diagnosed with IBD (Crohn's disease, ulcerative colitis)
- **Extended users**: Patient families/caregivers, gastroenterologists (viewing patient self-managed data)

### 1.4 Product Background
IBD is a chronic disease requiring lifelong management. Take the experience of a typical Crohn's disease patient:

```
Diagnosis → Drug therapy → Poor response & medication switch → Surgery → Post-op recovery → Multiple regimen adjustments
     → Biologic injections → Regular lab rechecks → Imaging/endoscopy follow-up
```

Information-management pain points patients face throughout this journey:
- **Scattered lab reports**: Paper reports, PDFs, hospital apps — fragmented data
- **Difficulty tracking indicator trends**: Cross-year comparison of key indicators such as CRP, fecal calprotectin, and ESR is difficult
- **Complex medication history**: Multiple drugs, dose adjustments, and reasons for discontinuation require complete records
- **Easily missed injection schedules**: Biologics have strict injection time windows
- **Doctor-patient information asymmetry**: Patients struggle to present a complete medical history clearly to doctors

### 1.5 Product Boundaries and Fact Tiers

#### 1.5.1 Product Boundaries (record only, remind only, describe only)

This product is a **disease-course recording and self-management tool**, not a diagnostic or treatment tool. The whole product observes the following boundaries:

1. **Record only**: Record patient-reported symptoms, lab/examination reports, medications and injections, and care-visit events; do not generate new medical conclusions.
2. **Remind only**: Remind "time for a recheck / time for an injection / time to verify" by date or explicit threshold; reminder text states facts and timing only, with no treatment instructions.
3. **Describe trends only**: Show values, direction, and threshold lines; do not judge "improving / worsening / at target", and do not output "recommend starting / stopping / increasing / decreasing medication".
4. **No diagnostic conclusions, no treatment advice, no automatic rewriting of doctor's orders**: Any doctor's order/appointment follows the latest record issued by the doctor; the product only records and validates (§2.2.3).
5. **Exception**: When red-flag symptoms appear (bloody stool, severe abdominal pain, etc.), only prompt "please contact your doctor / seek care as soon as possible" — do not explain the cause and do not give a management plan.

**Copy implementation (`core/ui/copy_policy.dart`, V13-40 implemented)**: out-of-bound wording is guarded by `kAdvisoryPhrases` (16 fixed phrases, e.g. "recommend rechecking", "recommend seeking care immediately", "recommend seeing a doctor", "recommend treatment", "should add"), and any module can self-check with `advisoryHitsIn(text)`. `test/boundary_copy_test.dart` scans `lib/` recursively and requires zero hits (excluding the phrase table itself). Only fixed phrases are banned, not the bare words "recommend/should/must": disclaimers, form validation, and the prohibition list itself are meta-text, and a bare-word scan would wrongly flag legitimate copy. All five interpretation pages mount `DisclaimerFooter`, whose `kBoundaryMarker` (record only, remind only, describe trends only) points back to §1.5; warning prompts use the single constant `kShowToDoctorPhrase` ("show it to your doctor at your follow-up visit").

#### 1.5.2 Three Fact Tiers (the meaning of every status label in this document)

| Status | Meaning | Basis for determination |
|---|---|---|
| ✅ App/server implemented | Corresponding entity/API/UI exists in this repository's code, and behavior matches the description | Code audit (`docs/audit-evidence/`) and P0 acceptance |
| ⚠️ Partially implemented / weaker than designed | An implementation exists but with gaps (missing fields, missing client, rules-only version, etc.) | Same as above |
| 🧩 Skill side validated, product not implemented | The personal disease-course management Skill v1.4.1 has validated the rules/wording on real medical records, but the App/server has **no** corresponding implementation | Skill version records (Appendix B) |
| ❌ Not implemented (planned / explicitly not doing) | No implementation, and this document does not commit to delivery | — |
| ➕ Implementation exceeds what this document describes | Code exists, not written in the original text | Code audit |

> V1.2 used only three tiers (✅/⚠️/❌), which caused "Skill validated" and "App implemented" to be conflated. From V1.3 on, every newly added module is labeled 🧩 first and changes to ✅ only after productization is complete.

---

## 2. Core Features

### 2.1 Laboratory Data Management

#### 2.1.1 Intelligent Lab Report Parsing

**Feature description**: Supports uploading hospital **lab report** PDFs; automatically extracts key data through a "Skill template first + AI fallback" dual-engine approach, and generates parsing templates (Skill) for hospital formats that have already been parsed — subsequent reports of the same kind apply them directly.

> **Implementation status (2026-11-02 code reconciliation)**:
> - Lab report parsing ✅ **App/server implemented** (the engine is server-side in `services/parse-worker`: Skill template hit → on miss, fall back to LLM/Vision; App/PC Web handle upload, confirmation, and "delete after use"). V1.2 wrote "lab/examination reports" in one sentence; V1.3 splits it — this item covers lab reports only.
> - **Examination report parsing ✅ App text-based implemented (V13-27) / 🧩 Skill side validated / ❌ server not implemented** (see §2.1.5): the App's `exam_parse.dart` covers five-level date priority (examination date > report date > report time > sample/ultrasound number > filename), the six-value type enum, merging multiple items of one report into 1 record with all item names in the note, splitting by date or independent body part, and routing missing key conclusions to the review queue. ✅ Server-side examination pipeline implemented (R14-16, §2.1.5); ❌ image-based OCR still needs a `tesseract` engine on the server.
> - The Skill template's `check_fn`, cross-line (multiline) extraction, and "partial Skill hit → AI completion" are all **❌ not implemented**; the `accuracy` field exists but is never computed.
> - Data-source labeling ✅ fixed (T2): the server writes `skill|ai` according to the job's real engine and the App writes all three tiers truthfully; old data is not back-filled.
> - App-side local Skill cache ✅ closed out (T3): local fast path for .txt text reports (local path only on a full hit; the file is not uploaded), clearable, and format-mismatch auto-invalidates.
> - Parsing archive governance **❌ not implemented (V1.3 new requirement, see §2.1.6)**: there is currently no review queue, no processed-PDF list, and no "date + item" dedupe key.
> - Date wording: the **App does not use the parsed report date** (entry date defaults to today and requires manual change); the server's confirm takes the value by `input.date > job.reportDate > today`. V1.3 requires adding a report-date field and display (§2.1.6).

##### Parsing Architecture: Dual-Engine Mode

```
User uploads PDF
    │
    ▼
┌──────────────────────┐
│  Skill template match │ ←── Learned hospital-format template library
│  (priority hit)       │
└──────────┬───────────┘
           │ miss
           ▼
┌──────────────────────┐
│  AI intelligent        │ ←── LLM + Vision capabilities
│  parsing engine        │
│  (general fallback)    │
└──────────┬────────────┘
           │
           ▼
┌──────────────────────────┐
│  Structured data output   │
│  + user confirmation/fix  │
└──────────┬────────────────┘
           │ first parse succeeds
           ▼
┌────────────────────────────┐
│  Auto-generate/update Skill │ ←── Deposited as the hospital's parsing template
└────────────────────────────┘
```

##### Engine 1: Skill Template Parsing (Fast Lane)

**Core idea**: Each hospital's report format is fixed. After the first parse, a Skill template is generated; subsequent reports of the same kind are directly extracted with the template — faster and more accurate.

**Skill template content** (✅ main body implemented; `check_fn`/`multiline` see the notes below):
```yaml
hospital: 某三甲医院A
report_type: 血常规（五分类）
version: 1.2
last_updated: YYYY-MM-DD

# Date extraction rules (priority top to bottom, stop on hit; must record date_source)
# ✅ Implemented: primary + fallback (2 levels)
# ⚠️ V1.3 new wording: fallback_2 (report time) and fallback_3 (filename fallback) are not yet implemented
date_extraction:
  primary: '(20\d{6})G\d+'                                    # 1. Sample number (8-digit date)
  fallback: '采集日期[:：]\s*(\d{4}[/-]\d{1,2}[/-]\d{1,2})'      # 2. Collection date
  fallback_2: '报告时间[:：]\s*(\d{4}[/-]\d{1,2}[/-]\d{1,2})'    # 3. Report time (date only, ignore hh:mm)
  fallback_3: '文件名日期 (\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})'  # 4. Filename fallback
  date_source: sample | collected | reported | filename          # which level hit (for traceability)

# Item extraction rules
items:
  - name: 白细胞计数
    alias: WBC
    pattern: '白细胞计数\s+([\d.]+)'
    multiline: true  # ⚠️ The field can be stored, but the parsing engine does not execute cross-line logic for now
    unit: '10^9/L'
    ref_range: [3.5, 9.5]   # default value only
    ref_source: mapping     # 🧩 when the PDF has a reference range, the PDF wins (pdf); the mapping default is used only when missing → not implemented
    value_operator: null    # 🧩 pure numbers are null; ">" / "<" / "a-b" forms keep their form and are not force-converted to numbers → not implemented
    qualitative: false      # 🧩 qualitative indicators keep the original text and do not participate in numeric comparison → not implemented
    check_fn: 'v < 3.5 or v > 9.5'   # ❌ not implemented; abnormality flagging actually uses numeric comparison against ref_range

  - name: 血红蛋白
    alias: Hb
    pattern: '血红蛋白\s+([\d.]+)'
    unit: 'g/L'
    ref_range: [130, 175]
    ref_source: mapping
    value_operator: null
    qualitative: false

  # ... more items (full indicator dictionary see §2.1.7)

# Special handling rules (⚠️ implemented: only two hardcoded rules, patient_id_mismatch / crp_multiline)
special_rules:
  - filter: 'patient_id_mismatch'  # medical-record-number mismatch filter (skip when the candidate value equals the medical record number)
  - filter: 'crp_multiline'        # CRP cross-line handling (match line by line, then check the value on the next line)

# 🧩 V1.3 new wording (validated on the Skill side, engine not yet implemented; see §2.1.7)
matching_rules:
  exclude_map:            # conflicting words must be excluded before contains-matching
    P:    ['碱性磷酸酶']
    CA:   ['粪便钙卫蛋白']
    CR:   ['肌酸激酶']
    ALB:  ['白蛋白/球蛋白比值', '球蛋白', '前白蛋白']
    TBIL: ['直接胆红素', '间接胆红素']
  value_rule: 'pure numbers take priority as the result value; <X / >X / a-b forms go to the reference range first; when indistinguishable, send to review — never guess'
  method_words: ['利德曼直接法', '免疫比浊法', '计算法', '速率法']   # detection-method words are skipped and do not participate in value extraction
```

**Skill template management** (⚠️ partially implemented):
- Each hospital can have multiple Skills (separated by report type) — ✅ (`hospital+reportType` unique key, minor version increments + `parentVersion` version chain)
- Skill version is auto-updated after user corrections — ✅ (the parse-confirm endpoint auto-creates/bumps versions)
- Skills are **shared** among users (community contributions) — ✅ (Web Skill community: scrubbed publishing, ratings, collaborative version bumping; no community UI on the App yet)
- Export/import of Skill templates — ✅ Web-side JSON import/export; none on the App
- Parsing accuracy statistics / usage count — ⚠️ `usageCount` is counted; the `accuracy` field exists but has no computation logic
- App-side local Skill cache — ✅ closed out (T3): local fast hit for .txt reports (file not uploaded), clearable in Settings, format-mismatch auto-invalidation; PDF/images still go through the cloud

##### Engine 2: AI Intelligent Parsing (General Fallback)

**Applicable scenarios**:
- Hospital report formats seen for the first time (no Skill template)
- Image-based/scanned PDFs (multimodal LLM recognition)
- Unusual report formats (non-standard layout; **handwritten-annotation recognition is not supported for now** ❌)

**AI parsing flow** (✅ implemented; Vision depends on multimodal model configuration):

| Step | Handling | Description |
|------|----------|-------------|
| 1. PDF reading | pymupdf | Extract text directly from text-based PDFs; pages with fewer than 40 characters of text are treated as scans and rasterized at 3x zoom |
| 2. Text/image understanding | Large language model (OpenAI-compatible API; up to 4 page images sent to the model) | Input raw text or images; AI understands the report structure and content |
| 3. Structured extraction | AI + rule validation | Output standardized JSON (item name / value / unit / reference range) |
| 4. Abnormality annotation | Rule engine | Automatically flag ↑/↓ according to reference ranges |
| 5. Result confirmation | User interaction | User confirms/corrects the extraction results; corrections feed back into the Skill |

**AI prompt design example** (✅ same source as the implementation):
```
You are a medical laboratory report parsing assistant. Please extract all test items
from the following lab report text and return them in JSON format with these fields:
- name: item name (in Chinese)
- value: numeric result (pure number; set to null when it cannot be converted to a number)
- value_raw: original report text (e.g. ">90", "negative")
- value_operator: operator (null / "<" / ">" / "~")
- qualitative: whether it is a qualitative indicator (true/false)
- unit: unit
- ref_min: lower bound of the reference range (if any; prefer the PDF original text)
- ref_max: upper bound of the reference range (if any; prefer the PDF original text)
- ref_source: reference-range source (pdf / mapping)
- flag: abnormality flag (↑/↓/null)

Special notes:
1. In some reports the item name and its value appear on two lines — identify the association
2. Filter out medical record numbers, sample numbers, and other non-lab numeric values
3. Distinguish upper-bound values like ">1800" from concrete values

Report text:
{report_text}
```

##### Dual-Engine Collaboration Mechanism

| Scenario | Processing path | Speed | Accuracy |
|----------|----------------|-------|----------|
| Skill template available | Template parsing → output | Extremely fast (<1s) | Extremely high (99%+) |
| First report from this hospital | AI parsing → user confirmation → generate Skill | Slower (3–5s) | High (95%+) |
| Image-based PDF | Vision AI → user confirmation | Slower (5–10s) | Moderately high (90%+) |
| Skill parsing fails | Fall back to AI parsing → update Skill | Medium | High |

> ⚠️ Speed/accuracy in the table above are **design targets**; there is currently no measured statistics. The AI path depends on LLM response times (default timeout 60s) and carries no <5s guarantee — see §4.3.

**Skill auto-generation/update logic** (⚠️ partially implemented):
1. User uploads a PDF, no matching Skill → AI parsing → user confirmation → **automatically generate a new Skill** ✅
2. User uploads a PDF, Skill parsing succeeds but misses fields → AI completes → user confirmation → **automatically update the Skill version** ❌ (a Skill hit returns immediately; there is no AI-completion step)
3. User manually corrects AI/Skill parsing results → **feed corrections back into the Skill** ✅
4. User gets tested at different hospitals → maintain independent Skills keyed by hospital (+ report type) ✅

**Output format** (⚠️ partially implemented):
- Chinese item names (not English abbreviations) ✅
- Chronologically arranged structured data tables ✅
- Abnormal values marked with ↑↓ ✅ (prefer the PDF report arrows; when there is no arrow, judge by the report reference range)
- Data source labels (Skill parsing / AI parsing / manual entry) ✅ written truthfully (T2: confirm uses the real engine; the App writes all three tiers; old data is not back-filled)
- **Separation of storage and display (V1.3 wording)**: persisted as a "lab header table + indicator detail" **long table** (current implementation, see §3.2); the **wide table is for display/export only** — columns = core indicators ∪ optional indicators that have ever appeared; a cell is left empty when not measured at that time; columns are not dynamically deleted per single report; when a new optional indicator is added, columns are added to the whole table.
- **Indicator-level traceability fields `confidence` / `aliases_hit` / `ref_source` / `value_operator` are V1.3 new requirements**, not persisted yet (see §3.1).

#### 2.1.2 Manual Entry
**Feature description**: Supports manual entry of lab data, adapted to the following scenarios:
- The report is on paper or an image and cannot be auto-parsed
- Historical data needs to be back-filled
- The patient is tested at different hospitals with inconsistent report formats

**Entry UI design** (✅ implemented):
- Grouped by lab category (complete blood count, liver function, inflammation indicators, etc.) ✅
- Each indicator shows its reference range as input reference ✅
- Automatic ↑ or ↓ prompt when an abnormal value is entered ✅
- ➕ Custom lab rows (items beyond the fixed panel)

#### 2.1.3 Indicator Trend Analysis
**Feature description**: Display the time trends of key indicators in chart form.

**IBD core indicator panel** (✅ 7 items on the first screen implemented; full indicator dictionary see §2.1.7):

| Indicator | Display wording (example default, subject to the report) | Clinical significance | Status |
|------|---------|---------|------|
| hs-CRP | Per the report reference range (example <5.0 mg/L) | Systemic inflammation activity | ✅ |
| ESR | Per the report reference range (example <15 mm/h) | Inflammation activity (lagging indicator) | ✅ |
| Fecal calprotectin | **Displayed per the report's reference range**; the stratification reference is listed separately: ≤50 negative / 50–150 gray zone / >150 suggests active inflammation (AGA 2023 scenario threshold), for prompt only | **Non-invasive biomarker** of intestinal inflammation (the diagnostic reference standard is endoscopy, not FCP) | ⚠️ Currently fixed at `<200`, pending change to stratification (see note below) |
| Lymphocytes | 1.1-3.2×10⁹/L (per report) | Immune status, infection risk with medication | ✅ |
| Albumin | 40-55 g/L (per report) | Nutritional status | ✅ |
| Hemoglobin | 130-175 g/L (per report) | Anemia assessment | ✅ |
| Uric acid | 208-428 μmol/L (per report) | Drug side-effect monitoring | ✅ |

> **V1.3 wording correction (important)**:
> - Fecal calprotectin **has no unified reference range**: different reagents/laboratories use different cut-offs (the report from Zhejiang University Sir Run Run Shaw Hospital used here is `<200 μg/g`; the default value in code `lab_panels.dart:69,172` comes from that report). **200 μg/g is neither a universal remission line nor an AGA guideline threshold** — AGA 2023 uses **<150 μg/g** to exclude active inflammation in the "symptom remission + recent endoscopic remission" scenario (Conditional, low-to-moderate certainty), <50 for low-risk post-surgery; a review treats 100–250 μg/g as a gray zone requiring retesting.
> - Therefore the display has two layers: ① **report reference line** (per the PDF); ② **guideline/literature reference line** (listed separately with a label and source); the two must not be merged into one. Delete the wording "gold standard" and "200 remission line".

**Trend analysis features** (⚠️ varies greatly by client):
- Custom time range (3 months / 6 months / 1 year / all) — ✅ PC Web (last 3 months / 1 year / all); ✅ App implemented (R14-06: a `SegmentedButton` with 3M / 6M / 1Y / all, defaulting to the last year)
- Multi-indicator overlay comparison (e.g. CRP + calprotectin) — ✅ PC Web ECharts; ✅ App implemented (R14-06: up to 3 indicators on one axis, colour palette plus a legend listing min/max/point count per indicator)
- Mark medication-change nodes on the chart — ✅ App implemented (R14-06: `medication_changes` dates drawn as grey vertical dashed lines with the same dates listed under the chart; several changes on one date draw a single line)
- Key threshold lines — ⚠️ not implemented as of now (V1.3 wording): must be **displayed in layers** with sources labeled (report reference range / guideline scenario threshold); do not use a single "calprotectin 200 remission line"; do not judge "remission / at target"
- Generate trend summary text — ⚠️ the App trend page shows only min/max/point count; the increase/decrease/stable direction summary and abnormality prompts are on the "AI/rules analysis" page ➕

#### 2.1.4 Examination/Imaging Report Management
**Feature description**: Manage non-lab examination reports (endoscopy, imaging, ultrasound, pathology, etc.) and record the structurable **activity score**.

**Supported examination types** (V1.3 aligns with the Skill enum, six values + compatibility mapping):
- Colonoscopy / MR enterography / CTE / Pathology / Ultrasound (color Doppler) / Other
- Compatibility mapping: the original "CT, X-ray, capsule endoscopy, small-bowel contrast" etc. are mapped into "Other" or the nearest type; the UI keeps the original report name, and the type enum is used only for statistics and filtering.

**Structured storage** (⚠️ partially implemented; examination body parsing see §2.1.5):
- Examination date, examination type, body part ✅ (the entry form additionally has "findings/score")
- Key findings (text summary) ✅; diagnosis conclusion, comparison with the previous exam ✅ **App implemented (V13-27 parse already writes the conclusion; R14-04 adds a manual entry point)**
  - **R14-04 implementation**: the new-examination dialog offers two optional inputs after "findings" — "diagnosis conclusion" and "comparison with the previous exam" — copying the report wording only, never auto-filled or rewritten; the list card shows "conclusion: …" / "comparison: …"; the timeline exam event payload carries `conclusion` / `compare` and the detail sheet renders them as "conclusion" / "comparison"; both blank values are stored as NULL (same rule as the report index and note), never as empty strings. The columns have existed since `exams` v14 but only the parse path wrote them.
- **Activity score `activity_score` (V1.3 new wording)**:
  - Colonoscopy records **SES-CD**: recorded per the standard scoring table (4 variables × 5 bowel segments, each 0–3; the stricture item subtotal caps at 11), **total score 0–56** (not 0–60); 0–2/3–6/7–15/≥16 are commonly used literature classifications, for display only, not a diagnostic conclusion.
  - Ultrasound/color Doppler records **IBUS-SAS** (International Bowel Ultrasound Segmental Activity Score): a weighted score with a theoretical range of 0–100 (4·BWT + 15·i-fat + 7·CDS + 4·BWS), which can actually exceed 100; **currently only the original text/value can be recorded** — no weighted calculation, threshold prompt, or trend (🧩 the Skill side has validated the excerpt of the original text).
  - Other examinations leave the score empty; **free text and numeric values must not be stored together**: split into `score_type / score_value / score_raw` (§3.1).
- Score capability tiers (V1.3 wording):

| Capability | Status |
|---|---|
| Ultrasound IBUS-SAS original text/value recording | 🧩 validated on the Skill side; the App has only free text, no field |
| Limberg blood-flow grade recording | ⚠️ can only be extracted by regex from free text (0–3, some materials use I–IV); must be interpreted together with bowel-wall thickness/layering, **does not represent overall activity** |
| SES-CD regex extraction | ⚠️ currently extracted from the `score` free text by `SES-?CD\s*([0-9.]+)`; no score-type/wording validation |
| IBUS-SAS numeric/trend | ❌ not implemented (no parsing at all currently) |
| Scoring-table version | ❌ no field (V1.3 new) |

- Imaging/report attachments: **examination report path/index 🧩 pending productization (§2.1.5)**; image attachments ❌ not implemented.

**Merge and split rules (V1.3 new, from Skill-validated wording)**:
- When a single report contains multiple examination items and **shares the same findings and impression paragraph**, merge into **1** record; the remarks column lists all item names; do not split by item.
- Split only when the dates differ, or when different body parts have **independent conclusion paragraphs**.
- Missing key conclusion → goes to the review queue (§2.1.6), not silently written.

#### 2.1.5 Examination/Imaging Report PDF Parsing (✅ App text-based implemented; ✅ Server pipeline implemented (R14-16); 🧩 Skill side validated; ❌ image-based OCR needs a server engine)

**Current state (2026-12-22)**: ✅ **App text-based implemented** (V13-27) — `exam_parse.dart` five-level date priority, six-value type enum, field extraction, dedupe, review-queue routing. ✅ **Server pipeline implemented (R14-16)** — new `modules/exam-parse` (`exam-parse.rules.ts` ports the App rules, `ocr.ts` probes a PATH `tesseract` engine, `exam-parse.service.ts` ingests drafts, `exam-parse.controller.ts` exposes `GET /api/v1/exam-parse/ocr-status`, `POST /api/v1/exam-parse/text`, `POST /api/v1/exam-parse/image`), reusing `ExamService`'s `exam|date|typeCode` idempotency key and `ParseReviewService`'s queue/processed list; missing date or missing key conclusion → `parse_review_queue` (`pending`) + `processed_pdf_log` (`failed`, `exam|nodate|<fileName>` when no date). Gates: `smoke:exams-parse` ok:true (created 1 / duplicate 1 / needsReview 3), `typecheck` 0 errors, `build` passes. Evidence: `docs/audit-evidence/R14-16.md`.

**Still missing**: the server has no PDF text-layer extraction (callers send extracted text) and no 3× rasterization for image-based reports; with no `tesseract` on PATH every image-based report goes to the review queue with a reason instead of being parsed. App↔server wiring for examination upload is also not done.

**Parsing flow (productization target)**:
1. **Text-based/image-based determination**: text-based reports extract text directly; pages with fewer than 40 characters are treated as scans, rasterized at 3×, and sent to multimodal recognition.
2. **Examination type recognition**: colonoscopy / MR enterography / CTE / pathology / ultrasound (color Doppler) / other.
3. **Date extraction priority** (stop on hit): `examination date` > `report date` > `report time` (date only) > date in the sample number/ultrasound number > filename date; if none hit → go to the review queue.
4. **Field extraction**: institution, key conclusion (excerpt of the original text, not rewritten), activity score (colonoscopy SES-CD / ultrasound IBUS-SAS original text), report path.
5. **Write**: dedupe by "date + type" (same date and same type counts as an update); merge/split rules see §2.1.4.
6. **Failure handling**: missing key conclusion or parse failure → go to the review queue (§2.1.6); never write silently.

**Report retention policy (relationship with "delete after use")**:
- Examination reports **retain the report path/index by default** (for revisit traceback and annual-report rechecking); deletion of the original follows user authorization and §4.1; deleting the original **does not delete** the processed list, dedupe key, or structured results.
- The App now keeps the report path in `exams.report_path` (V13-18) and the list can copy that index; "delete the original but keep the index" already holds at the field level. The App does not delete originals itself (the user manages them), and the server has no examination-original policy.

**Acceptance wording**: re-uploading the same colonoscopy report → no new examination record is added; missing key conclusion → the file appears in the review queue.

#### 2.1.6 Parse Review, Dedupe, and Processed List (✅ implemented on both App and server)

**Current state**: ✅ **App implemented** — review queue `parse_review_queue` (v17), processed-PDF list `processed_pdf_log` (v18), record-level dedupe (V13-17: same date + same item/type adds no row and never overwrites the old one, with an on-screen notice); the examination parse chain has used the same queue/list/dedupe since V13-27. ✅ **Server implemented (R14-15, 2026-12-22)** — new tables `parse_review_queue` (status `pending`/`manual_fixed`/`dismissed`, unique key `app_user_id + file_name`, repeated failures of the same file merge into `fail_count`) and `processed_pdf_log` (`kind` = `lab`/`exam`, `status` = `done`/`updated`/`skipped_duplicate`/`failed`/`pending`, unique key `app_user_id + dedupe_key` idempotent) plus migration `1728200000000-AddParseReview.ts`; new `modules/parse-review` exposes `POST/GET /api/v1/parse-review/queue`, `GET /api/v1/parse-review/queue/pending-count`, `GET/PATCH /api/v1/parse-review/queue/:id`, `POST/GET /api/v1/parse-review/processed-pdfs`, all filtered by the authenticated user's `appUserId` and returning 404 across users. In `parse.service.ts`, `enqueue` with `needsReview: true` now **really writes** `awaiting_review` and enqueues a review row, and `confirm` closes the job's `pending` rows by `parseJobId` and returns `reviewResolved`. Gates: `smoke:parse-review` ok:true, `typecheck` 0 errors. Evidence: `docs/audit-evidence/R14-15.md`.

**2.1.6.1 Review queue** (entered when parsing fails or key fields are missing):

| Field | Description |
|---|---|
| File name / PDF path | Source location |
| Recognized fields | Convenient for manual back-fill |
| Missing fields | e.g. date not recognized / missing key conclusion / no indicator parsed |
| Failure reason | Parse-failure classification (text-layer failure, image-recognition failure, field missing) |
| Added date / status | `pending` (awaiting review) / `manual_fixed` (manually corrected) |

Determination rules (consistent with the Skill): **lab** — "date + at least one core or optional indicator" is enough to write; only when the date is missing or no indicator is parsed at all does it enter the queue. **Examination** — the date, type, and key conclusion must all be present to write; any missing → enter the queue.

**2.1.6.2 Processed PDF list**:

| Field | Description |
|---|---|
| File name / file size | File size is used to identify "same name but updated content" |
| Date / type | Lab / examination |
| Dedupe key | Lab = date + item; examination = date + type |
| Processed date / status | `done` / `updated` / `skipped_duplicate` / `failed` / `pending` |

**2.1.6.3 Dedupe rules**:
- Lab: same date and same item → update that row, do not insert; different item → append.
- Examination: same date and same type → treated as an update.
- Same-name files: a change in file size or dedupe key counts as a new file; only when both match is it judged a duplicate.
- A duplicate upload lands in `skipped_duplicate` with a prompt; never silently discarded.

**2.1.6.4 Relationship with "delete after use"**: deleting the cloud original must not delete the list, dedupe key, or review status (otherwise it is impossible to tell "whether this report has been processed").

#### 2.1.7 Lab Indicator Dictionary and Matching Rules

**Dictionary composition (V1.3 target)**: **14 core indicators** (entering abnormality reminders and the first-screen trends) + **26 optional indicators** (extracted when the report has them; missing ones do not error and do not enter review).

**14 core**: CRP hs-CRP, ESR ESR, FCP fecal calprotectin, WBC white blood cells, Hb hemoglobin, LYM lymphocytes, NEU neutrophils, PLT platelets, ALB albumin, ALT alanine aminotransferase, AST aspartate aminotransferase, CR creatinine, UA uric acid, eGFR estimated glomerular filtration rate.

**26 optional**: FOB fecal occult blood, ALP alkaline phosphatase, GGT γ-glutamyl transpeptidase, TBIL total bilirubin, DBIL direct bilirubin, IBIL indirect bilirubin, TP total protein, GLB globulin, A/G albumin/globulin ratio, PA prealbumin, FER ferritin, FE serum iron, TSAT transferrin saturation, TIBC total iron-binding capacity, B12 vitamin B12, FOL folate, VD 25-hydroxyvitamin D, CA calcium, P phosphorus, MG magnesium, TG triglycerides, TC total cholesterol, LDL-C low-density lipoprotein cholesterol, HDL-C high-density lipoprotein cholesterol, CK creatine kinase, BUN urea, plus any other items appearing in the report.

**Current implementation (2026-11-02, App `lab_panels.dart`)**: 6 panels, 29 indicators after dedupe. Already built in: BUN, ferritin, vitamin B12, folate, calcium, prealbumin, etc.; **not built in**: TG / TC / LDL-C / HDL-C / CK / FOB / 25-OH-VD / phosphorus / magnesium (they can be entered manually as "custom rows", but custom rows have no reference-range input → no ↑/↓ flag is produced).

**Matching and exclusion rules (🧩 validated on the Skill side, product not implemented)**:
1. Alias hits prefer **exact matching**, then **contains matching**; contains matching must first exclude conflicting words.
2. Conflict exclusion: phosphorus↔alkaline phosphatase; calcium↔fecal calprotectin; creatinine↔creatine kinase; albumin↔albumin/globulin ratio, globulin, prealbumin; total bilirubin↔direct/indirect bilirubin; total protein↔albumin, globulin, prealbumin, ferritin; γ-glutamyl transpeptidase↔ALT/AST.
3. When a single item has multiple candidate values, take the first complete match; the rest go to review, never silently discarded.
4. **Value rules**: pure numbers take priority as the result value; `<X` / `>X` / `a-b` go to the reference range first; detection-method words (e.g. "利德曼直接法", "免疫比浊法", "计算法", "速率法") are skipped; when a line has multiple pure numbers and the reference range cannot distinguish them, send to review — never guess.
5. Special values `<0.5`, `>90`, etc. keep the original text; qualitative indicators (e.g. fecal occult blood) are recorded per the report's original text, with no numeric comparison.

---

### 2.2 Medication Management

#### 2.2.1 Current Medication Regimen
**Feature description**: Record all currently used drugs and their details.

**Drug information fields** (⚠️ one difference: no separate "indication" field; merged into remarks/adjustment reason):

| Field | Description | Example | Status |
|------|-------------|---------|--------|
| Drug name | Generic name + brand name | Upadacitinib (Rinvoq) | ✅ |
| Drug class | Mechanism classification | JAK inhibitor | ✅ |
| Indication | Treatment goal | Crohn's disease maintenance therapy | ⚠️ merged into remarks/adjustment reason |
| Dose | Single dose | 15mg | ✅ |
| Frequency | **Administration frequency** (a different concept from "monitoring frequency", the latter see §2.2.4) | Once every other day | ✅ (includes frequency↔time-point linkage) |
| Route | Oral/subcutaneous/intravenous | Oral | ✅ |
| Start date | Date started | — | ✅ |
| Status | Active/paused/stopped | Active | ✅ |

#### 2.2.2 Medication History Timeline
**Feature description**: Completely record all drugs ever used, dose adjustments, and reasons for discontinuation.

**Record dimensions** (⚠️ partially implemented):
- Drug switch chain + discontinuation reason ✅ (the server additionally has adjust/pause/resume/stop/switch switch-chain APIs ➕)
- Side-effect records (shingles, recurrent infections, etc.) and severity ✅ App implemented (R14-03: `adverse_events` table + "Analysis → Adverse reactions" entry/list/severity filter; weight 75 enters the timeline; facts only, no advice)
  - ✅ Synced to the server (R14-07): pushes via `POST /api/v1/medications/:id/adverse-events` and records the returned `server_id` (DB v31), so repeated sync taps do not create duplicates; failures stay on device for a later retry, and a missing login/server only shows a notice. One-way device → server only; no pull-back.
- Independent dose-adjustment records ✅ App implemented (`medication_changes` v23, V13-22; V13-30 adds mandatory stop reason, consistency check against current medication, and `legacy_code` traceability) — one dose adjustment produces exactly one `dose_change` with before/after values; ❌ the server still has only five values → the V1.3 target is **medication change history** (§2.2.5, seven change-type enums; the server has adjust/pause/resume/stop/switch but no event table, and adjust does not support route changes)
- Discontinuation duration and recovery process ✅ (reflected by start/end dates)

**Timeline visualization** (✅ lists history by start time; full disease-course timeline see §2.4.1):
```
2023        2024           2025                        2026
├─Humira──┤─Amjevita─────┤─Upadacitinib 3→stop→1→stop→┤─Upadacitinib every other day──→
                                                        └─+Risankizumab─→
                                ↑shingles      ↑cold not resolving
```

#### 2.2.3 Biologic Injection Management
**Feature description**: Injection scheduling and recording designed specifically for patients using biologics.

**Supported injectable drugs** (✅ 8 implemented, exceeding the original list of 5):
- Risankizumab (Skyrizi/喜开悦) — IL-23 inhibitor
- Infliximab (Remicade) — TNF-α inhibitor
- Adalimumab (Humira/Amjevita) — TNF-α inhibitor
- Ustekinumab (Stelara) — IL-12/23 inhibitor
- Vedolizumab (Entyvio) — integrin inhibitor
- ➕ Golimumab, certolizumab, upadacitinib (oral), etc.

**Scheduling rules (V1.3 correction, important)**:
1. **Doctor's order/appointment takes precedence**: the next injection date takes "the latest doctor's order or appointment date"; the product **does not automatically rewrite the doctor's order**.
2. **Mechanical calculation is for validation only**: last actual date + 56 days (every 8 weeks) is only a reference value; when it differs from the appointment date, **keep the appointment date** and record the difference in the remarks.
3. **No automatic shifting**: after an injection delay, subsequent planned dates are not silently shifted by the product; any adjustment is decided by the doctor's order. **Server implemented (V13-35)**: `rescheduleDelay` defaults to off (only `rescheduleDelay === true` shifts); enabling it also requires `rescheduleConfirmed: true`, otherwise `400` with the message that shifting only moves later planned dates as a reference and never rewrites the doctor's order. The response carries `reschedulePolicy: "doctor_order_priority"` and a `shifted` count, and `note` states that the doctor's order / appointment date itself was not rewritten. `upcoming` and the deviation baseline now prefer `nextAppointment`. App local completion writes only the actual date and does not shift.
4. **Next appointment field**: `Injection` gains `nextAppointment` (next appointment date) and `scheduleRule:"doctor_order_priority"` (§3.1). The current code has no such field; "next injection" is derived from the earliest incomplete plan date.
5. **Induction/maintenance dual frequency**: the server already has 4 biologic induction/maintenance protocol libraries (skyrizi/humira/stelara/entyvio), **not wired into the App** (the App generates a single interval and `phase` marks induction only on the first dose) → ❌ pending productization (worklist V13-20 / T11).
6. **Actual-date deviation reason may be added (2026-11-02 user addition, not mandatory)**: clinically there is no strong objection to injection dates differing by a few days; the product treats the deviation as **an explainable personal record** — when the actual injection date differs from the planned date (or the latest appointment date) by **≥1 day**, prompt and **allow (but not require)** a deviation reason. A patient-side record is not equivalent to archival evidence in a hospital system, so no mandatory validation is performed.
   - **Optional**: deviation reason (enum: doctor_adjusted / appointment_conflict / illness / travel_work / forgot / supply / other).
   - **Optional**: note (reason description).
   - **System calculation**: deviation days = actual date − planned/appointment date (positive = delayed, negative = early), read-only display, not user-editable.
   - **Boundary**: the deviation enters only the injection record and timeline summary (e.g. "delayed 5 days: appointment conflict"); **no adherence scoring, no automatic adjustment of subsequent schedules, no change to the doctor's order**; whether to adjust the regimen is decided by the doctor.

**Scheduling features and implementation status**:

| Feature | Status |
|---|---|
| Start date + fixed interval generates an injection calendar (monthly calendar preview) | ✅ |
| Distinguish induction vs maintenance frequency | ❌ App not wired to the protocol library; the server has the protocol library |
| Reminder X days before injection (day-of/1/2/3/7 days configurable) | ✅ local notification (T4) |
| Record the actual injection date (may differ from the plan) | ✅ ("got it today"; the App writes locally only) |
| Auto-shift subsequent schedules after a delay | ⚠️ implemented on the server and on by default; **from V1.3 changed to default off / second confirmation** |
| Next appointment date (overrides the mechanical calculation) | ❌ no field (V1.3 new) |
| Injection overdue prompt | ⚠️ only the home/detail page "overdue N days" text, no standalone reminder (see §2.11) |
| Actual-date deviation reason (optional when ≥1 day + deviation-days display) | ✅ App implemented (V13-44): 7-value enum + optional note, never blocking, deviation days read-only; the server `complete` rejects codes outside the enum |

**Example schedule for risankizumab (package-insert wording, for reference only, not the patient's own doctor's order)**:
```
Induction (IV infusion 600mg, W0 / W4 / W8):
  Week 0  → [date]
  Week 4  → [date]
  Week 8  → [date]

Maintenance (SC injection, every 8 weeks from Week 12; 180mg or 360mg, per doctor's order):
  Week 12 → [date] first SC dose
  Week 20 → [date]
  Week 28 → [date]
```
> Basis: CD induction 600 mg IV at W0/4/8; maintenance **180 mg or 360 mg** SC every 8 weeks from W12 ("use the lowest effective dose"). Liver enzymes/bilirubin should be checked before treatment, and age-appropriate vaccines should be completed per the current immunization program (the product only records, it does not judge whether vaccination is possible). The upadacitinib CD regimen is induction 45 mg qd × 12 weeks, maintenance 15 mg qd (30 mg qd for refractory/severe cases, per doctor's order), which differs from the 8-week induction for UC. The patient's own injection log and next appointment are governed by the medical record/doctor's order; the PRD does not fix specific dates.

#### 2.2.4 Medication Monitoring List and Monitoring Frequency (🧩 Skill side validated, product not implemented)

**Feature description**: Maintain per drug "what to monitor, how often planned, last result, whether a follow-up visit has occurred", used to prompt monitoring due dates; does not generate doctor's orders.

**Monitoring frequency enum** (`planned_frequency`): `as_directed` (per doctor's order) | `P1M` | `P3M` | `P6M` | `P12M` | `per_injection` (check after each injection).

**List header**:

| Drug | Monitoring item | Planned frequency | Latest date | Result | Follow-up done | Remarks |
|---|---|---|---|---|---|---|

**Suggested monitoring items (examples only, frequency per doctor's order)**: upadacitinib — shingles/infection symptoms, liver function, lipids (TG/TC/LDL-C/HDL-C, derived from the lab table), CK (derived from the lab table), complete blood count; risankizumab — TB/hepatitis B screening, infection symptoms, injection-site reactions (`per_injection`); common — absolute lymphocyte count, neutrophils, liver and kidney function.

**Rules**:
- `as_directed` **is not judged overdue**; it only prompts "recheck per doctor's order"; enum values are used only when the doctor gives a specific frequency.
- Lipids/CK etc. **are displayed as derived from the lab table and are not re-entered in this table**.
- Overdue determination: when the planned frequency is reached and there is no corresponding latest result/follow-up record → enters the to-do list (§2.11).
- **Current status**: ❌ no monitoring table, no overdue determination; this is only a V1.3 new requirement.

#### 2.2.5 Medication Change History (✅ App implemented v23 + V13-30; ✅ server implemented all seven types, R14-14)

**Feature description**: Record "regimen change" events (distinct from the injection records of "each administration"), used to explain the temporal relationship between indicator fluctuations and regimen adjustments.

**Change types (seven enums)**: `start` start, `stop` stop, `dose_change` dose adjustment, `route_change` route change, `frequency_change` frequency change, `hold` hold, `resume` resume.

**Header**:

| Date | Drug | Change type | Before | After | Reason/basis | Source | Remarks |
|---|---|---|---|---|---|---|---|

**Rules**:
- Write the change history first, then update "current medication"; current medication keeps only the latest regimen.
- Reason/basis should be excerpted from the original doctor's order or follow-up conclusion as much as possible, without rewriting.
- Distinguish from injection records: injection records log "each administration", the change history logs "regimen changes"; the first start of a drug is logged once on each side.
- **App implementation (v23, V13-22; V13-30 rules)**: seven change types stored in `medication_changes`; legacy values `adjust/pause/resume/stop/switch` map to `dose_change`/`hold`/`route_change`/`stop`/`resume` with the original value kept in `legacy_code` (v27) for traceability; unknown types are rejected instead of being dumped into an "other" bucket. **Stopping a drug requires a reason**, enforced both in the dialog and in the repository (`ArgumentError`), so no UI bypass can write a reason-less stop; legacy rows without a reason only show a hint and are never rewritten. The change history is compared with "current medication": if the latest change is a stop while the drug is still marked in use/paused, an orange banner lists the mismatch; if the latest change is a start/resume/dose change and the drug is missing from current medication, the gap is reported. Mismatches are only surfaced, never auto-corrected (same doctor-order-priority principle as §2.2.3). The UI also shows the "current regimen (derived from the change history)".
- **Current status**: ✅ App data layer and UI (v23 + V13-30: seven change types, mandatory stop reason, consistency check against current medication); ❌ the server still exposes only `adjust/pause/resume/stop/switch` APIs (`medication.controller.ts:56-113`), implemented as "stop old + create new + reason text", so they **cannot distinguish dose_change / frequency_change / route_change / hold / resume**; `adjust` does not support route changes. App-side seven-type changes are not yet synced with the server.

---

### 2.3 Surgery Record Management

#### 2.3.1 Structured Storage of Surgery Information
**Feature description**: Record the complete information of surgery, supporting text + imaging attachments.

**Field design** (⚠️ the entry form has only 6 fields; the rest have columns but no entry point):

| Field | Description | Status |
|------|-------------|--------|
| Surgery date | Precise to the day | ✅ |
| Surgery type | Resection/plasty/stoma, etc. | ✅ |
| Surgical site | Small intestine/colon/rectum, etc. | ✅ |
| Intraoperative findings | Lesion description (text + schematic) | ✅ text part App implemented (R14-05: fillable and editable in the add/edit dialog, blank stored as NULL); schematic ❌ |
| Surgical procedure | Description of the specific operation | ✅ |
| Resected length | Length of the resected bowel | ✅ |
| Anastomosis method | KONO-S/end-to-end/side-to-side, etc. | ✅ App implemented (R14-05: fillable and editable in the add/edit dialog, blank stored as NULL) |
| Intraoperative score | e.g. Crohn's disease surgical score | ❌ |
| Postoperative score | Postoperative assessment | ❌ |
| Lead surgeon | Name | ✅ |
| Attachments | Photos/scans of the surgical record | ❌ |

#### 2.3.2 Surgical Schematic Management
**Feature description**: Support uploading intraoperative schematics, annotating lesion locations and surgical procedures.

- ❌ **The whole section is not implemented**: the App currently has no image upload/annotation capability; the "total bowel length/remaining length" fields are also absent.

---

### 2.4 Disease-Course Timeline

#### 2.4.1 Unified Timeline

**Feature description**: Align all disease-course events onto **a single timeline**, as the data source for follow-up review and visit summaries.

**Rules (V1.3 new)**:
- **Single timeline**: this timeline is the product's only timeline; no parallel views such as a "treatment timeline" are created.
- **Incremental append**: after each new/updated record, insert events incrementally; do not rebuild the whole thing; a full-section rebuild is possible on manual request.
- **Display window**: by default scroll the most recent **12 months**; earlier events are kept in a "Historical events (>12 months)" group, not deleted.
- **Sorting**: multiple events on the same day follow a fixed weight — medication change > injection > care visit > examination > laboratory test > symptom > vaccine > nutrition > psychology; events with the same weight on the same day are ordered by creation time.

**Event types and status**:

| Event | Status |
|---|---|
| Laboratory test (lab) | ✅ |
| Medication start/adjustment/stop (med / med_end) | ✅ |
| Injection completed/planned (inj_done / inj_plan) | ✅ |
| Examination/imaging/endoscopy/pathology (exam) | ✅ |
| Surgery (surgery) | ✅ |
| Quality-of-life scale (qol) | ✅ |
| Care visit / hospitalization / emergency | ❌ No recording module (§2.8) |
| Vaccine / infection screening | ❌ No recording module (§2.10) |
| Nutrition (weight / special diet) | ❌ No recording module (§2.9) |
| Symptom check-in | ❌ Not in the timeline (the existing 8 types do not include symptoms) |
| Disease events (diagnosis/relapse/complication) | ❌ Not implemented |
| Adverse reaction events | ❌ Table/API exists but not aggregated into the timeline |
| Psychology (PHQ-2 / GAD-2) | ❌ No recording module (§2.7.4) |

**Interaction design** (⚠️ partially implemented):
- Filter by event type ✅
- Zoom by year/month ❌
- Tap an event to view details ❌
- Export/share ❌ (see §4.1 for the print view)

#### 2.4.2 Visit Summary Generation
**Feature description**: Automatically generate a structured visit summary so that patients can quickly report their condition to the doctor during an outpatient visit.

> **Implementation status (2026-10-26) ⚠️**: the App can generate summary text with one tap (current medications ✅, recent core lab tests ✅, recent injections ➕, symptom summary ➕); **patient information and the recent imaging paragraph are missing**; "points of attention" is a fixed disclaimer sentence rather than auto-generated; after generation only regeneration is supported, with **no sharing/export**. The doctor side has a separate server-assembled disease-course summary (last 5 lab tests / 7 days of symptoms / medications / pending injections) that can be copied and used ➕.

**Summary content**:
```
[Patient information] [Patient name], male, [age] years old, diagnosed with Crohn's disease for over 3 years

[Current medications]
1. Upadacitinib 1 tablet every other day (JAK inhibitor)
2. Risankizumab, maintenance phase, subcutaneous injection every 8 weeks

[Recent lab tests ([date 3])]
[CRP value] | [ESR value] | [calprotectin value]
[lymphocyte value] | [uric acid value]

[Recent imaging]
Abdominal ultrasound ([date]): Limberg [grade], [findings]

[Points of attention]
1. Calprotectin is still elevated; continued monitoring is required
2. Lymphocytes are persistently low; risk of infection
3. Uric acid is persistently elevated
```

---

### 2.5 Reminders and Follow-up

> **Implementation status (2026-10-27) ✅ main body completed (T4/T6)**: all three reminder types are **local notifications** (no network dependency), and the **copy has been de-identified** (contains no drug names/doses/medical-record fields, locked by tests): injection (multiple lead times configurable, including the same-day slot), medication (daily timer, off by default, created when a drug comes into use / cancelled on discontinuation), recheck (custom date, creation/cancellation persisted); a unified scheduler re-schedules all three types at once. Remote push (FCM) is optional and has not been verified on a real device because Firebase credentials are missing; OBI video reminders and automatic recheck-item suggestions **remain unimplemented**. Medication adherence check-in ✅ (morning/noon/evening slots + monthly calendar).

#### 2.5.1 Injection Reminders
- Push a reminder 3 days and 1 day before the injection — ✅ multiple lead times selectable (same day/1/2/3/7 days) local notification (T4)
- The same-day reminder carries the relevant documents/medical insurance card — ✅ generic copy for the same-day slot (T6)
- Remind patients taking subcutaneous drugs to watch the OBI operation video — ❌

#### 2.5.2 Recheck Reminders
- Automatically suggest recheck times based on the medication regimen — ❌ (compliance constraint: medical advice is not generated automatically; the copy notes "please follow your doctor's advice")
- Remind patients of the list of items requiring a recheck — ❌
- Support custom reminders — ✅ custom-date reminder (T6, creation/cancellation persisted)
- Overdue monitoring reminder (medication monitoring plan due) — ❌ not implemented (§2.2.4, §2.11); `as_directed` (as directed by the doctor) is never judged overdue, it only shows "recheck as directed"

#### 2.5.3 Medication Reminders
- Daily/every-other-day reminder for oral drugs — ⚠️ the daily timer reminder is implemented (T6, based on drugs in use, time configurable); linkage by administration frequency such as "every other day" is not done
- Record medication adherence — ✅ medication check-in calendar / per-slot statistics ➕

---

### 2.6 Data Visualization

#### 2.6.1 Disease Activity Dashboard
**Feature description**: Combine multiple indicators to show the current disease activity.

> **Implementation status (2026-10-26) ✅**: the home-page disease activity card + detail page are implemented.

**Dashboard elements (V1.3 wording corrections)**:
- Inflammation triad indicator status lights (CRP/ESR/calprotectin) ✅ — threshold/classification lines must carry a source label (report reference range vs. guideline threshold); do not write "remission/on target" conclusions
- Ultrasound composite assessment ⚠️: currently only a vertical list of "Limberg blood flow grade" (0–3, some materials record I–IV); **it does not represent overall disease activity**, and bowel wall thickness/layering must be considered; IBUS-SAS quantification ❌
- SES-CD score display ⚠️: currently the value is extracted from free text by regular expression; from V1.3 on, display by "score sheet version + total score 0–56 + literature classification (0–2/3–6/7–15/≥16)", **no "improved/worsened" conclusion**
- Current medication regimen card ✅
- Countdown to the next injection/recheck — ⚠️ injection countdown ✅ (including days overdue); recheck countdown ❌ (no "next recheck" data model)

#### 2.6.2 Annual Health Report
**Feature description**: Automatically generate a health summary report each year.

> **Implementation status (2026-10-26) ✅ main body implemented** (the V1.0 note "temporary manual implementation" is outdated and has been removed in this version): entering the report page automatically builds a report for the **most recent complete year**; it includes a **year-on-year comparison with the previous year** (number of lab tests / check-in days / injections / average abdominal pain), an **examination/surgery summary**, medication adjustment records, and text sharing. Still missing: automatic push on cross-year expiry, the "trend of annual key indicator changes" chart (lab tests are currently counted only), and a PDF version of the report.

**Report content**:
- Trend of annual key indicator changes — ⚠️ counts and year-on-year comparison only, no trend chart
- Medication adjustment records ✅
- Examination/surgery record summary ✅
- Comparison with the previous year ✅

---

### 2.7 Symptom and Quality-of-Life Management

> This module draws on the design ideas of competitors such as MyCrohnsAndColitisTeam and MyGut, filling the gap left by the early PRD in the dimension of patients' daily self-management.

#### 2.7.1 Daily Symptom Diary
**Feature description**: Spend 1-2 minutes each day recording the day's symptom status, forming longitudinal symptom data.

**Record items** (✅ the existing items are implemented; V1.3 adds 4 items pending implementation):

| Category | Record item | Form | Status |
|------|--------|------|------|
| Abdominal pain | Severity (0-10 points) | Slider | ✅ |
| Diarrhea | Frequency + character (Bristol stool scale types 1-7) | Number + selection | ✅ |
| Bloody stool | None/small amount/obvious | Single choice | ✅ |
| Abdominal distension | Severity (0-10 points) | Slider | ✅ implemented (T1); historical dirty values migrated to blank + flagged (prompt card, not silently overwritten) |
| Fatigue | Severity (0-10 points) | Slider | ✅ |
| Nausea | Yes/no | Toggle | ✅ |
| Oral ulcers | Yes/no | Toggle | ✅ |
| Joint pain | Yes/no + location | Toggle + selection | ✅ (knee/ankle/hand/elbow/back/other) |
| Custom | Patients can add personal items of interest | Text | ✅ |
| Overall feeling | Better than yesterday/same/worse | Single choice | ✅ |
| **Weight (kg)** | Numeric value (used for BMI and weight-loss prompts) | Number | ❌ not implemented (V1.3 new; §2.9) |
| **Fever/body temperature (℃)** | Numeric value | Number | ❌ not implemented (V1.3 new; the Flare 🔴 level condition depends on this field) |
| **Acute exacerbation (flare)** | Yes/no | Toggle | ❌ not implemented (V1.3 new) |
| **Nocturnal symptoms** | Yes/no (distinct from "number of night awakenings") | Toggle | ❌ not implemented (V1.3 new) |

**Interaction design** (✅):
- A permanent "check in today" entry on the home page, completed within 1 minute ✅
- Quick templates supported ("same as yesterday" / "better/worse than yesterday") ✅
- Calendar view: color depth represents symptom severity ✅ (a heat calendar of the last 6 weeks, unrecorded days in gray)
- Unrecorded dates shown in gray as a prompt, encouraging continuous recording ✅

#### 2.7.2 Bowel Movement Records
**Feature description**: The most core daily indicator for IBD patients — fine-grained tracking of bowel movements.

**Record items** (✅ all implemented; check-in automatically syncs to the detail table to avoid duplicate entry ➕):
- Time ✅
- Frequency (accumulated for the day) ✅
- Character (Bristol stool scale types 1-7) ✅
- Urgency (yes/no) ✅
- Bloody stool (none/present on wiping/obvious) ✅
- Mucus (yes/no) ✅

**Data value**:
- Correlation analysis with calprotectin, CRP and other indicators — ⚠️ not implemented (what is implemented is the **food × bowel movement correlation** observational analysis ➕, see §5.5)
- Discover food–bowel movement pattern associations ✅ (including a lag window)
- Provide objective data for doctor visits instead of subjective descriptions ✅

#### 2.7.3 Flare Warning (Flare Checker)
**Feature description**: Assess whether there is a current flare risk based on symptom data and historical patterns.

> **Implementation status (2026-10-26) ⚠️**: the three-level warning is implemented, but the determination is a **local rule engine** (thresholds + consecutive deterioration), not AI/ML; it does not reference pre-flare historical patterns; the 🔴 level lacks the "fever >38°C" condition (no body temperature field); the warning summary has no outbound entry; the assessment result **is not persisted** (no FlareAssessment storage, no confidence level).

**Three-level warning mechanism** (✅ rule-based version; copy de-advised per §1.5):

| Level | Trigger condition | Prompt text (states facts only + a care-seeking prompt) |
|------|---------|------|
| 🟢 Normal | Symptom scores stable, bowel movements normal | Continue recording |
| 🟡 Watch | Symptoms worsen for 3 consecutive days, or bowel movement frequency spikes | Symptoms have changed recently; you can show the trend to your doctor at your follow-up visit |
| 🔴 Warning | Bloody stool, severe abdominal pain (the fever condition is not implemented; no body temperature field) | Symptoms appear that require timely medical attention; please contact your doctor / seek care as soon as possible |

> Copy prohibition: do not write medical advice such as "recommend rechecking CRP + calprotectin"; instead write "you can show the trend at your follow-up visit / please consult your doctor". The complete rule table is in §2.11.

**AI-assisted judgment** (❌ target design, not yet implemented):
- Comprehensive assessment combining daily symptom data + recent lab indicators + medication status — ⚠️ only one line of recent lab text
- Reference the symptom patterns before historical flares — ❌
- Automatically generate a symptom summary at warning time that can be sent directly to the doctor — ❌

#### 2.7.4 Quality-of-Life Assessment
**Feature description**: Periodically assess the overall impact of the disease on quality of life.

**Assessment scales** (⚠️ the scales are complete, but the scoring criteria must be corrected per V1.3):
- **SF-36 (non-licensed simplified version)** ⚠️ 36 items, uniform 0–4 anchors, self-computed 8 domains 0–100; **the items are a rewritten version, and the domain mapping differs from the standard (implemented GH1/PF8/RP5/BP2/VT4/SF5/RE5/MH5, standard GH5/PF10/RP4/BP2/VT4/SF2/RE3/MH5), with no reverse scoring and no PCS/MCS**. Therefore the 0–100 domain scores **must not be compared with standard SF-36/RAND-36 norms or literature scores**; the UI/export must not use "SF-36 score" to imply a standard score; the suggested name is "quality-of-life self-assessment (simplified version)".
- **Short IBDQ** ⚠️ currently implemented as a **custom 10 items, 1–5 scoring, total score 10–50** (bands 40/30 are product-customized); the standard **SIBDQ** is 1–7 scoring, total score 10–70, with no recognized cutoff. **The two are not equivalent** and must not be interchanged or compared with literature SIBDQ scores; if the standard SIBDQ is adopted in the future, it will be listed as a new requirement (work list V13-06).
- **PHQ-9** ✅ 9 items, 0–3 each, bands 0–4/5–9/10–14/15–19/≥20.
- **PHQ-2 / GAD-2** 🧩 2 items each, 0–6 points, **≥3 suggests further assessment** (a positive result should be followed up with the full scale); "monthly" is a product cadence, not a guideline requirement (currently not implemented, V1.3 new).
- ➕ MiniQoL mini scale, 5 items (product-customized).
- "Once a month / once a quarter" cadence ❌ no reminder/due prompt (currently purely manual); see the lightweight monthly screening above.

**Application scenarios**:
- Longitudinal tracking of quality-of-life change trends ✅
- Assess the overall improvement of the treatment regimen on quality of life ⚠️ (combined with the pre/post-medication comparison on the AI/rule analysis page)
- Identify mental health risks (PHQ-9 grading) ✅

#### 2.7.5 Sleep and Stress Tracking
**Feature description**: Sleep quality and psychological stress are important triggers of IBD flares.

**Record items** (✅ all implemented, merged into the daily check-in and saved at once):
- Sleep duration ✅
- Sleep quality (1-5 points) ✅
- Difficulty falling asleep (yes/no) ✅ (field name `sleepInsomnia`)
- Night awakenings (count) ✅
- Stress level (1-10 points) ✅
- Stress source (work/family/disease/other, optional) ✅

**Data correlation** (❌ not implemented):
- Analyze the delayed correlation of "high stress → symptoms worsen a few days later" — ❌ (the only lag correlation in the whole repository is food × bowel movement)
- Identify patterns between sleep quality and abnormal bowel movements — ❌
- Provide patients with quantifiable self-management suggestions — ❌

#### 2.7.6 Medication Therapy Evaluation
**Feature description**: Patients subjectively evaluate the drugs they have used, helping other patients reference them.

**Evaluation dimensions** (✅ all implemented):
- Overall efficacy (1-5 stars) ✅
- Side effect severity (none/mild/moderate/severe) ✅
- Side effect types (multi-select: infection, rash, gastrointestinal reactions, headache, etc.) ✅
- Whether still in use ✅
- Text evaluation (optional) ✅ (upload whitelist validation + hash signature, privacy hardening ➕)

**Community sharing** (✅ server-side aggregation):
- Aggregate ratings by drug ✅ (online aggregation, falls back to local aggregation on failure)
- Filter by IBD type (Crohn's disease vs. ulcerative colitis) ✅
- Does not replace doctor's advice, for reference only ✅

#### 2.7.7 Same-City Patients and Care-Seeking Guide
**Feature description**: Help patients find same-city IBD patients and high-quality IBD specialty resources.

**Same-city patients** (⚠️ partially implemented):
- Match same-city IBD patients based on geographic location ⚠️ actually a **manual city selection/dropdown**, not location matching; precise location is not collected (privacy design ➕)
- Anonymous display (nickname + city, no real name shown) ✅ (pseudo-anonymous hash)
- Can form local groups (e.g. "Hangzhou IBD patient group") ❌ not implemented
- ➕ Same-city anonymous posts (offline drafts)

**Care-seeking guide** (⚠️ static data):
- Recommended IBD specialty hospitals/departments in each city ⚠️ built-in static data for 8 hospitals
- Doctors' areas of expertise (e.g. surgical/medical/complex) ⚠️ only coarse-grained tips/specialty
- Care-seeking process guide (registration, examinations, hospitalization experience) ❌
- Medical insurance policy experience sharing ❌

### 2.8 Care Visits, Hospitalizations, and Emergency Visits (🧩 Skill side validated, product not implemented)

**Feature description**: Record "events" rather than "summary text", used to align care visits/hospitalizations with lab tests, symptoms, and injections, and to serve as the data source for the timeline and the visit summary.

**Header**:

| Date | Department | Doctor | Chief complaint | Management | Hospitalized | Discharge summary path | Remarks |
|---|---|---|---|---|---|---|---|

**Additional fields**: For hospitalizations, also record the admission date, discharge date, and admission number (optional); for emergency visits, record the reason for the visit and the disposition.

**Rules**:
- Record facts only (time, department, chief complaint, management, disposition); do not write diagnostic conclusions or treatment advice.
- Distinguish this from the visit summary in §2.4.2: this module is the "care visit event record"; the summary is the "external report text".
- **Current status**: ❌ no record page/table/API (only visit-summary text assembly); the document has no "care visit / hospitalization / emergency visit record" fields at all.

### 2.9 Nutrition Status Record (🧩 Skill side validated, product not implemented)

**Feature description**: Track weight, BMI, and special-diet phases longitudinally, as input for nutrition risk and weight-loss prompts.

**Header**:

| Date | Weight (kg) | BMI | Special diet | Start–end | Remarks |
|---|---|---|---|---|---|

**Rules**:
- BMI is computed from weight + height; **when height is missing, leave BMI blank and do not estimate** (height is a patient configuration item; example 175 cm).
- Special-diet phases record the plan name and the start/end dates (e.g. "enteral nutrition phase"); a daily diet diary is not required.
- **Nutrition-related lab tests are displayed as derived from the lab table and are not re-entered by hand**: albumin, 25-OH-VD, ferritin, serum iron, transferrin saturation, total iron-binding capacity, folate, B12, calcium, phosphorus, magnesium (see §2.1.7).
- Weight-loss prompt: at least 2 records in the last 4 weeks with an interval of ≥7 days, and a drop of ≥5% from the highest value in the last 4 weeks → prompt attention to nutrition and mention it at the follow-up visit (§2.11).
- **Current status**: ❌ no weight/height/BMI/special-diet fields; §5.5 has only rough calorie/protein logging (local table).

### 2.10 Vaccination and Infection Screening (🧩 Skill side validated, product not implemented)

**Feature description**: Record the vaccine and infection-screening items, dates, doses, and results before and after immunosuppressive therapy, for follow-up review and medication-safety review.

**Item list (examples; the doctor's orders prevail)**:
- Infection screening: HBV / HCV serology, tuberculosis (TST and/or IGRA, chest X-ray when necessary), VZV immune status, EBV / CMV (as appropriate), HIV (in at-risk populations).
- Vaccines: hepatitis B, herpes zoster (recombinant), influenza (annual), pneumococcal, COVID-19 booster, RSV (≥60 years old, per guidelines).

**Header**:

| Date | Category (vaccine/screening) | Item | Dose no. | Result | Remarks |
|---|---|---|---|---|---|

**Rules**:
- **Record only; do not judge whether vaccination/treatment is needed**; the copy is fixed as "please consult your doctor for details".
- May be shown as an optional section in the visit summary.
- **Current status**: ❌ this module does not exist anywhere in the document (nor in the code).

### 2.11 Alert Rule Table and To-Do Center (🧩 rule definitions come from the Skill, product not implemented)

**Feature description**: Manage reminders and to-dos centrally through a rule table, avoiding divergent copy across modules; rules only prompt, and give no diagnosis or treatment advice.

| # | Rule | Trigger condition | Data source | Output (prompt text) | Status |
|---|---|---|---|---|---|
| 1 | Infection risk | Absolute lymphocyte count < 1.1×10⁹/L | Lab table | Lymphocyte count is low; you may tell your doctor at the follow-up visit | ❌ |
| 2 | Inflammatory activity | CRP ≥ 5 mg/L **and** FCP ≥ 200 μg/g (the FCP threshold follows the report/stratification basis, with the source noted) | Lab table | Inflammatory markers show activity; please discuss with your doctor | ❌ |
| 3 | Injection appointment | ≤ 7 days until the next injection | Injection record | Please confirm the injection appointment on {next injection date} | ⚠️ Local notification exists (generic copy) |
| 4 | Injection overdue | Today > next injection date and no updated record | Injection record | {Date} has passed; please verify whether the injection was given and update the record | ⚠️ Countdown copy only |
| 5 | Monitoring overdue | Monitoring frequency due and not done (`as_directed` is never overdue) | Medication monitoring | This monitoring item has reached its planned time; please arrange it per your doctor's orders | ❌ |
| 6 | Parse failure | PDF parsing failed or key fields missing | Parsing job | This file needs manual verification | ❌ |
| 7 | Weight loss | ≥2 records in the last 4 weeks at intervals ≥7 days, and ≥5% below the 4-week high | Nutrition record | Weight loss; please pay attention to nutrition and mention it at your follow-up visit | ❌ |
| 8 | New abnormality in a single indicator | A core indicator was normal for 3 consecutive prior results and is abnormal this time | Lab table | {Indicator} newly abnormal; mention it at your follow-up visit | ❌ |
| 9 | Repeated abnormality in a single indicator | The same core indicator is abnormal for 2 consecutive results and no reminder was issued before | Lab table | {Indicator} repeatedly abnormal; mention it at your follow-up visit | ❌ |
| 10 | Symptom trend | On each update, output the last-4-weeks bowel-movement count / abdominal pain trend; **display only, never judge "worsening"** | Symptom diary | Trend summary (no conclusion) | ⚠️ Partial (analysis page text only) |

**To-do center**: a rule hit → generates a to-do item, with completion trace kept; example output format:
```
## To-dos (auto-generated, reminders only)
- [ ] Confirm the injection appointment on {next injection date}
- [ ] Recheck the absolute lymphocyte count (last {date})
- [ ] To verify: key conclusion not recognized in {file name}
- [ ] {Indicator} newly/repeatedly abnormal; mention it at the follow-up visit
```

**Notes**: The single-indicator rules cover only core indicators (CRP, ESR, FCP, WBC, Hb, LYM, NEU, PLT, ALB, ALT, AST, CR, UA, eGFR); an already-persistent abnormality is not re-flagged repeatedly and is reflected only in the trend. The current code has only the three-level symptom alert (bloody stool / abdominal pain ≥8 / worsening for 3 consecutive days / sudden increase in bowel movements) and the three rules "continuous rise / persistent bloody stool / sudden increase in bowel movements"; all the rest are not implemented.

---

## 3. Data Model

### 3.1 Core Entities

> The following is the **target logical model**; the implementation differences from the current code entities are in §3.2 (V1.1 reconciliation conclusions).

```
Patient (patient)
├── basicInfo: name, sex, date of birth, medical record number, diagnosis date, IBD type, height (cm, used for BMI; if missing, BMI is left blank and not estimated)
├── medications[]: medication records
├── labResults[]: lab test results
├── examinations[]: examination/imaging records
├── surgeries[]: surgery records
├── injections[]: injection records
└── timeline[]: disease-course event timeline

Medication (medication record)
├── drugName: drug generic name
├── brandName: brand name
├── category: drug category (JAK inhibitor / IL-23 inhibitor / TNF-α inhibitor, etc.)
├── dosage: dose
├── frequency: frequency
├── route: route of administration (oral / subcutaneous / intravenous)
├── startDate: start date
├── endDate: stop date (may be empty)
├── status: status (in use / paused / stopped)
├── reason: reason for adjustment
└── adverseEvents[]: adverse event records

LabResult (lab test record; stored as a header table + detail long table, converted to a wide table for display)
├── date: test date
├── reportDate: report date (optional; distinct from the collection date)
├── hospital: testing hospital
├── items[]: lab item list (long table: one row per indicator)
│   ├── nameNorm / nameRaw: normalized name / name as printed in the report
│   ├── value: result value (nullable)
│   ├── valueRaw: result as printed (`<0.5`, `>90`, `negative`, etc.)
│   ├── valueOperator: operator (null / "<" / ">" / "~")
│   ├── qualitative: qualitative result as printed (FOB, etc.)
│   ├── unit: unit (matched by known unit patterns, not by column position)
│   ├── refMin / refMax: reference range lower/upper limits (nullable)
│   ├── refSource: reference range source (pdf first / mapping default)
│   ├── confidence: parsing confidence (optional, new in V1.3)
│   ├── aliasesHit: aliases hit (optional, new in V1.3)
│   └── flag: abnormality flag (↑/↓/empty; the report arrow takes priority)
└── source: source (skill|ai|manual, three values, record level)

Examination (examination record)
├── date: examination date
├── type: examination type (colonoscopy / MR enterography / CTE / pathology / ultrasound (color Doppler) / other)
├── bodyPart: body part examined
├── findings: findings (excerpted verbatim, not rewritten)
├── diagnosis: diagnostic conclusion
├── activityScore: activity score
│   ├── scoreType: score type (SES-CD / IBUS-SAS / Limberg / other)
│   ├── scoreValue: value/grade (nullable)
│   ├── scoreRaw: text as printed in the report (must be kept)
│   └── tableVersion: scoring table version (e.g. the SES-CD standard table; nullable)
├── mergeRule: merge/split flag (multiple items of one report merged → item names in the remarks column)
├── reportPath: report file path/index (§2.1.5; the original may be deleted, the index is kept)
├── comparison: comparison with the previous one
└── attachments[]: image attachments (❌ not implemented)

Surgery (surgery record)
├── date: surgery date
├── type: surgery type
├── surgeon: lead surgeon
├── findings: intraoperative findings
├── procedure: surgical procedure
├── resectedLength: resected length (cm)
├── totalLength: total organ length (cm)
├── anastomosis: anastomosis method
├── intraopScore: intraoperative score
├── postopScore: postoperative score
└── diagram: surgical schematic

Injection (injection record)
├── drug: drug name
├── plannedDate: planned date
├── actualDate: actual date
├── deviationDays: deviation in days (actual − planned/scheduled; positive = delayed, negative = early; computed by the system, read-only; new in V1.3)
├── deviationReason: deviation reason (optional; doctor_adjusted / appointment_conflict / illness / travel_work / forgot / supply / other; new in V1.3)
├── deviationNote: deviation note (optional; new in V1.3)
├── nextAppointment: next appointment date (latest doctor's order/appointment; new in V1.3)
├── scheduleRule: scheduling rule (doctor_order_priority; new in V1.3)
├── phase: phase (induction / maintenance)
├── dose: dose (risankizumab maintenance 180 mg or 360 mg, per doctor's orders)
├── route: route of administration (intravenous / subcutaneous / oral)
├── weekNumber: week number
├── rescheduleLog[]: reschedule trace (delayDays / shiftedCount / source; new in V1.3)
└── notes: remarks (record the discrepancy when the appointment differs from the +56-day reference value)

ParseSkill (parsing template)
├── hospital: hospital name
├── reportType: report type (blood routine / liver function / ultrasound, etc.)
├── version: template version number
├── dateExtraction: date extraction rules (regular expression)
├── items[]: item extraction rule list
│   ├── name: item name in Chinese
│   ├── alias: English abbreviation
│   ├── pattern: extraction regular expression
│   ├── multiline: whether cross-line extraction is supported
│   ├── unit: unit
│   ├── refRange: reference range
│   └── checkFn: abnormality determination logic
├── specialRules[]: special handling rules
├── source: source (AI-generated / user-contributed / community download)
├── accuracy: parsing accuracy
├── usageCount: number of uses
├── sharedToCommunity: whether published to the community
└── ratings: community rating

SymptomDiary (symptom diary)
├── date: record date
├── painLevel: abdominal pain level (0-10)
├── diarrheaCount: diarrhea count
├── stoolType: Bristol stool scale (types 1-7)
├── bloodyStool: bloody stool (none / small amount / obvious)
├── bloating: bloating level (0-10)
├── fatigue: fatigue level (0-10)
├── nausea: nausea (yes / no)
├── mouthUlcer: mouth ulcer (yes / no)
├── jointPain: joint pain (yes / no + location)
├── customItems[]: custom record items
├── overallFeeling: overall feeling (better than yesterday / same / worse)
├── weightKg: weight (new in V1.3; ❌ not implemented)
├── temperatureC: body temperature (new in V1.3; ❌ not implemented)
├── nocturnalSymptom: nocturnal symptoms (new in V1.3; ❌ not implemented)
└── flareFlag: flare flag (new in V1.3; ❌ not implemented)

BathroomRecord (bowel movement record)
├── dateTime: time of bowel movement
├── dailyCount: which movement of the day
├── stoolType: Bristol scale (1-7)
├── urgency: urgency (yes / no)
├── blood: degree of bloody stool
├── mucus: mucus (yes / no)
└── notes: remarks

SleepStressRecord (sleep and stress record)
├── date: record date
├── sleepHours: sleep duration
├── sleepQuality: sleep quality (1-5)
├── difficultyFallingAsleep: difficulty falling asleep (yes / no)
├── nightWakes: number of night awakenings
├── stressLevel: stress level (1-10)
└── stressSource: stress source

FlareAssessment (flare assessment)
├── date: assessment date
├── level: alert level (🟢 normal / 🟡 watch / 🔴 warning)
├── triggerFactors[]: trigger factors
├── symptomSummary: symptom summary
└── recommendation: prompt text (no treatment advice)

MedicationChange (medication change history; §2.2.5, 🧩 to be implemented)
├── date: change date
├── drug: drug
├── changeType: start / stop / dose_change / route_change / frequency_change / hold / resume
├── before / after: summary before/after the change
├── reason: excerpted verbatim from the doctor's order / follow-up conclusion
├── source: outpatient / inpatient / doctor's order / patient record
└── note: remarks

MonitoringItem (medication monitoring; §2.2.4, 🧩 to be implemented)
├── drug: drug
├── monitorItem: monitoring item
├── plannedFrequency: as_directed / P1M / P3M / P6M / P12M / per_injection
├── lastDate: most recent date
├── result: result
├── reviewed: whether reviewed at follow-up
└── note: remarks

Encounter (care visit / hospitalization / emergency visit; §2.8, 🧩 to be implemented)
├── date: visit date
├── encounterType: outpatient / inpatient / emergency
├── facility / department / doctor: facility / department / doctor
├── chiefComplaint: chief complaint
├── management: management (fact record)
├── admittedAt / dischargedAt / admissionNo: hospitalization info (optional)
└── dischargeSummaryPath: discharge summary path

NutritionRecord (nutrition status; §2.9, 🧩 to be implemented)
├── date: record date
├── weightKg: weight
├── bmi: BMI (left blank when height is missing; not estimated)
├── specialDiet: special diet plan
├── dietStart / dietEnd: start/end dates
└── note: remarks

VaccinationRecord / InfectionScreening (vaccines and infection screening; §2.10, 🧩 to be implemented)
├── date: date
├── category: vaccine / screening
├── item: item (HBV/HCV/tuberculosis IGRA/TST/VZV/EBV/CMV/influenza/pneumococcal/herpes zoster/COVID-19, etc.)
├── doseNo: dose number (vaccine)
├── result: result (screening)
└── note: remarks

PsychCheck (lightweight psychological screening; §2.7.4, 🧩 to be implemented)
├── date: date
├── phq2: 0-6
├── gad2: 0-6
└── workAffectedDays: days of work/study affected

ParseReviewQueue (verification queue; §2.1.6, ❌ not implemented)
├── fileName / pdfPath: file info
├── recognizedFields / missingFields: recognized / missing fields
├── reason: failure reason
├── addedAt / status: added date / pending|manual_fixed
└── note: remarks

ProcessedPdfLog (processed PDF list; §2.1.6, ❌ not implemented)
├── fileName / fileSize: file info
├── date / type: date / lab test|examination
├── dedupeKey: date + item (lab test)|date + type (examination)
├── processedAt / status: processing date / done|updated|skipped_duplicate|failed|pending
└── note: remarks

TimelineEvent (unified timeline; §2.4.1, ⚠️ currently a runtime aggregation, no unified table)
├── at: event time
├── type: lab test / symptom / medication change / injection / care visit / examination / vaccine / nutrition / psychology / disease / adverse reaction
├── refId: source record ID
├── payload: summary fields
└── sortWeight: same-day sort weight
```

### 3.2 Implementation Differences (V1.3 reconciliation, 2026-11-02)

> Legend: ✅ consistent ｜ ⚠️ partial / weaker than the model ｜ 🧩 Skill side validated, App not implemented ｜ ❌ no implementation. Code evidence: `docs/audit-evidence/v13-code-evidence.md`.

| Entity | Key points of the target model | Skill side | App/server implementation (2026-11-02) |
|---|---|---|---|
| Patient | Basic info + height (for BMI) | — | ✅ Server entity complete (incl. medical record number); ⚠️ shared types lack the medical record number, no height field |
| Medication | Medication records + change history | 🧩 Seven change-history types | ✅ Ten fields; ❗no change-event table (see MedicationChange) |
| LabResult | Header table + indicator detail long table + wide-table display | 🧩 confidence/aliases/wide-table definition | ✅ header table + detail long table; ⚠️ no wide-table display, no indicator-level traceability fields |
| LabItem | nameNorm/nameRaw, refMin/refMax/refSource, valueOperator | 🧩 refSource/valueOperator | ⚠️ name/ref split columns already exist; `refSource`/`valueOperator`/`confidence`/`aliasesHit` ❌ |
| Examination | Structured + activityScore + reportPath | 🧩 examination parsing validated | ⚠️ **client-local table only; no server entity/API (P0 blocker)**; activityScore/reportPath/mergeRule ❌ |
| Surgery | Structured + attachments | — | ⚠️ client-local table only; scores/schematic/attachments ❌ |
| Injection | + nextAppointment / scheduleRule / rescheduleLog | 🧩 doctor's orders take priority | ✅ core consistent; ⚠️ no nextAppointment; server `rescheduleDelay` defaults to shifting forward (conflicts with the boundary); App not connected to the protocol library |
| MedicationChange | Seven change event types | 🧩 | ❌ no event table; server has only adjust/pause/resume/stop/switch, adjust does not support route |
| MonitoringItem | Monitoring plan + frequency enum | 🧩 | ❌ none |
| Encounter | Care visit / hospitalization / emergency visit | 🧩 | ❌ none (only visit-summary text assembly) |
| NutritionRecord | Weight/BMI/special diet | 🧩 | ❌ none; only rough food calorie/protein logging (local table) |
| VaccinationRecord / InfectionScreening | Vaccines/screening + dose/result | 🧩 | ❌ none |
| PsychCheck | PHQ-2 / GAD-2 / days affected | 🧩 | ❌ none (only PHQ-9) |
| ParseSkill | Template + version chain | 🧩 | ⚠️ split into two tables; no `check_fn`; `multiline` stored but not executed; `specialRules` hardcoded in two ways; `accuracy` has a column but no statistics |
| ParseReviewQueue | Verification queue | 🧩 | ❌ none (`awaiting_review` is only an enum, unused) |
| ProcessedPdfLog | Processed list + dedupe key | 🧩 | ❌ no client-side list; server `GET /parse/jobs` has no consumer |
| SymptomDiary | Symptoms + weight/body temperature/nocturnal symptoms/flare | 🧩 | ⚠️ server lacks mouth ulcer/joint pain/custom items/sleep/stress; weight/body temperature/nocturnal symptoms/flare missing across the whole stack |
| BathroomRecord | Detailed bowel movement table | — | ⚠️ merged into the check-in + client detail table; no independent server entity |
| SleepStressRecord | Sleep and stress | — | ⚠️ merged into SymptomDiary (`sleepInsomnia` means "difficulty falling asleep"); client only |
| FlareAssessment | Persistence + rule table | 🧩 10 rule categories | ❌ not persisted; the existing rules are only 3 symptom rules (§2.11) |
| TimelineEvent | Unified timeline | 🧩 | ⚠️ runtime aggregation of 8 types, no unified table; missing care visit/vaccine/nutrition/psychology/symptom/disease/adverse reaction |

**New V1.3 determination**: V1.2 listed "client-local table only" merely as an implementation difference; V1.3 upgrades it to **server-side examination/surgery is a prerequisite blocker for parsing and trends** (work list V13-18).

---

## 4. Non-Functional Requirements

### 4.1 Data Security

> This section was verified sentence by sentence against the code on 2026-10-26 and matches the implementation except for the export formats.

- Patient health data encryption: **client-side** local database SQLCipher (AES-256) + cloud backup AES-GCM end-to-end ciphertext (the server stores ciphertext only and cannot decrypt it) ✅ **accurate** (mobile App only; PC Web stores data as plaintext in localStorage, and sensitive operations are advised to go through the App); server-side parse/sync transit data is currently **stored in plaintext** ✅ accurate (parse jobs and business CRUD are plaintext; the ciphertext snapshot channel is the exception); field-level encryption (AES-256-GCM DEK) is the target design and not yet implemented ✅ accurate (the client has an encryption function but no caller; except for the doctor-authorized wrappedDek re-wrapping)
- Local storage first, cloud sync optional ✅ (cloud sync is a manually triggered end-to-end ciphertext snapshot; see §4.2.7)
- **"Delete after use"** ➕: after parse confirmation, the cloud PDF original is deleted by default (idempotent, a dedicated delete endpoint + `sourceDeleted` status); note that "delete after use" covers only the original — the parsed structured data is retained as business needs require
- **Archive traceability (V1.3 new requirement)**: when deleting the original, the product must retain "the processed-PDF list, dedupe keys, review-pending status, and examination report path index"; otherwise it cannot determine whether "this report has already been processed" (§2.1.6).
- **Examination report retention policy (V1.3 new requirement)**: examination reports keep their path/index by default (traceable, and annual reports can be re-checked); image attachments are still ❌. Boundary with "delete after use": deleting the original does not delete the index.
- **Backup scope (V1.3 new requirement)**: the productized form corresponds to the "export directory convention" — a backup is a whole-directory export organized by date, covering all record modules (lab/examination/symptom/medication/injection/change history/visit/nutrition/vaccine/psychology), and it must guarantee that "what you export is what you can restore"; the directory must not be placed in a public cloud drive, and it must be de-identified before sharing.
- Data export support — ⚠️ **actually JSON / CSV / Excel(xlsx) + browser print** (App: multi-table CSV + JSON backup; Web: JSON/CSV/Excel + print view); **PDF file generation and DOCX are not implemented** (V1.0's "JSON/PDF/DOCX" was inaccurate and has been corrected; the print view can be saved as a PDF by the user)
- Privacy design aligned with the medical-data principles of the Personal Information Protection Law (local first, minimal upload, explicit authorization); the DPIA and informed-consent **templates are in the repository** (`docs/compliance/`, T7), **the formal compliance text awaits legal finalization** (the templates carry a ⛔ annotation); the non-diagnostic/non-treatment statement is permanently visible on 5 interpretation pages (T7); the production security review checklist is in `docs/security-checklist.md`
- ➕ Security hardening (implemented items not recorded in the PRD): CORS allowlist + Swagger disabled in production; multi-layer rate limiting for login/upload/session/authorization code + XFF not trusted by default; production configuration guard; file path traversal/IDOR protection; Skill regex ReDoS protection; community-publish de-identification allowlist; push payload contains no medical-record information; DPoP-lite device proof-of-possession (server core implemented, request-level signature verification pending enablement)

### 4.2 Client Type Planning

#### 4.2.1 Overall Architecture

```
┌─────────────────────────────────────────────────────┐
│                Backend service layer                │
│    User mgmt | Data storage | AI parsing | Push     │
└─────┬─────────────┬─────────────┬─────────────┬─────┘
      │             │             │             │      
┌─────┴─────┐ ┌─────┴─────┐ ┌─────┴─────┐ ┌─────┴─────┐
│Mobile App │ │WeChat Mini│ │    PC     │ │  Doctor   │
│  (core)   │ │  (light)  │ │    Web    │ │   (Web)   │
└───────────┘ └───────────┘ └───────────┘ └───────────┘
```

> **Implementation status (2026-10-26) ✅**: all four clients have landed — Mobile App (Flutter), WeChat Mini Program (Taro 3.6 + React, 5 pages), PC Web (React 18 + Vite + ECharts), and Doctor-side Web (a standalone Vite React application).

#### 4.2.2 Mobile App (Android + iOS) — Primary Client

**Positioning**: the core platform for daily patient use, carrying high-frequency interaction scenarios

**Features suited to the App** (✅ broadly complete; sleep/stress have been merged into the daily check-in):

| Feature module | Rationale | Status |
|---------|------|------|
| Daily symptom diary | High-frequency operation, must be recordable at any time | ✅ (abdominal bloating missing, see §2.7.1) |
| Bowel movement record | Immediate need, reported on the go | ✅ |
| Injection/medication reminders | Require system-level push notifications | ⚠️ injection = local notification; medication reminders missing |
| Flare warning | Real-time assessment combined with symptom data | ✅ (rule-based version) |
| PDF photo upload | Uses the phone camera | ⚠️ actually a file picker (pdf/txt/png/jpg), **no camera capture yet** |
| Injection schedule calendar | Daily viewing | ✅ |
| Sleep/stress record | Daily check-in | ✅ |

**Technical approach** (✅ consistent with the implementation):
- Cross-platform framework: **Flutter** ✅
- Local database: **SQLCipher (sqflite_sqlcipher)**, key stored in the system Keychain/Keystore ✅
- Push service: local notifications (flutter_local_notifications) ✅ + FCM remote push (optional; credentials to be configured, real-device verification blocked)
- Camera/photo library: ⚠️ file selection only, camera not wired up

**Offline capability** (✅):
- The symptom diary and bowel movement records support offline entry and automatic sync once back online — ⚠️ offline entry ✅ (local authoritative database); "automatic sync" see §4.2.7 (manual ciphertext snapshot)
- Downloaded lab reports can be viewed offline ✅
- Injection/medication reminders do not depend on the network ✅ (local notifications)

#### 4.2.3 WeChat Mini Program — Lightweight Entry

**Positioning**: lowers the customer-acquisition barrier and provides a lightweight service, suited to users who do not habitually download a standalone App

**Features suited to the mini program** (⚠️ differs from the plan):

| Feature module | Rationale | Status |
|---------|------|------|
| Lab report viewing | Convenient viewing of already-synced data | ✅ (views core indicators via the API) |
| Injection/recheck reminders | WeChat message push, no extra App required | ⚠️ the subscription message template ID is a placeholder (pending WeChat appid/template configuration); the injection page is read-only display |
| Visit summary viewing/sharing | Forward directly to a doctor within WeChat | ✅ (text-copy sharing) |
| Symptom diary (simplified) | 1-minute quick check-in | ✅ (abdominal pain/bowel movement + Bristol/overall feeling, stored locally) |
| Community interaction | Naturally fits WeChat's social scenarios | ❌ not implemented |
| Skill community browsing | Browse/download parsing templates shared by other users | ❌ not implemented |

**Features not suited to the mini program**:
- PDF upload and parsing (mini-program file operations are restricted) — ✅ indeed not implemented
- Complex trend charts (screen and interaction are limited) — ⚠️ actually a value list, no charts
- Offline capability — ⚠️ actually has lightweight local temporary storage (check-ins write to local storage); opposite to V1.0's "does not cache local data", corrected
- Push reminder reliability is inferior to a native App — ✅ (template messages not yet configured)

**Technical approach** (✅):
- **Taro 3.6 + React** cross-platform framework ✅
- Shares the backend API with the App (`@ibd/api-client`) ✅
- WeChat login is an **optional association** (not a login wall) ⚠️ the mini program's WeChat login is only a local marker; the backend jscode2session/OAuth is not wired up

**Customer-acquisition strategy** (product strategy, no implementation involved):
- The mini program serves as a **trial entry point**: after users experience the core features, guide them to download the full App
- Scan-to-follow in hospital settings (e.g. a QR code in the IBD outpatient waiting area)
- Share mini-program cards in patient groups for zero-install propagation

#### 4.2.4 PC Web — Deep Analysis Platform

**Positioning**: for scenarios requiring deep data management and analysis; a large screen is better suited to complex operations

**Features suited to the Web** (⚠️ differs from the plan):

| Feature module | Rationale | Status |
|---------|------|------|
| Multi-year lab data comparison table | Large tables are easier to browse on a PC | ⚠️ data requires JSON import (localStorage) and is not interoperable with App data |
| Multi-indicator trend charts | Clearer on a large screen | ✅ ECharts multi-indicator overlay + time range |
| PDF batch upload and parsing | File operations are more convenient on a PC | ✅ real upload chain (presign → upload → parse → confirm → delete after use) |
| Surgery record management | Complex form filling is more comfortable | ✅ examination/surgery edit forms |
| Annual health report | A complete report is easier to read/export on a PC | ❌ not implemented (the annual report is App-only) |
| Visit summary editing/export | Editing and PDF export are smoother on a PC | ⚠️ print view only (data printing), no editor/PDF generation |
| Data export (JSON/Excel) | File operations are more natural on a PC | ✅ JSON/CSV/Excel(xlsx) + JSON import for device migration |
| Skill template management | Creating/editing parsing templates requires detailed forms | ✅ `/skills` template CRUD + JSON import/export; `/skill-community` community |

**Technical approach** (✅):
- Frontend: **React 18 + Vite + ECharts** ✅ (Excel export uses ExcelJS)
- Responsive design ✅
- Print optimization: browser print view ✅

**Usage scenarios**:
- Pre-visit preparation: organize disease-course data on a PC, generate a visit summary, print it, and take it to the hospital
- Deep analysis: compare multi-year lab trends, medication milestones, and indicator changes
- Data management: batch-import historical PDF reports and manually backfill data

#### 4.2.5 Doctor-Side Web (V2.0) — Doctor-Patient Collaboration

**Positioning**: a dedicated interface for doctors to view patient self-managed data and annotate advice

**Features** (⚠️ complete backend, relatively simple frontend):
- View a patient's disease-course data after authorization ✅ (minimum disclosure by authorization scope: lab/symptom/warning/summary)
- View the patient's symptom diary and flare warnings ⚠️ symptoms ✅; warnings are a simplified rule prompt (bloody-stool count in the last 7 days)
- Annotate medical advice (e.g. "recommend a calprotectin recheck") ✅ (≤500 characters, persisted)
- Sync the disease-course summary during a remote consultation ⚠️ generates/copies the disease-course summary on demand; no automatic "consultation session" sync
- ➕ Authorization audit log (view/advice traces), authorization revocation/expiry, and patient-side visibility

**Technical approach** (⚠️ differs from the plan):
- Standalone Web application, data isolated from the patient side ✅
- Doctor identity authentication — ⚠️ **actually a self-entered practicing certificate number (optional) + manual administrator review**; automatic practice-license verification is not implemented
- Patient-initiated authorization mechanism (scan code/invite code) — ⚠️ the **authorization code** (TTL + scope allowlist + rate limiting) is implemented; "scan code" has not landed on either side (the doctor side displays a text code and the patient side enters it manually); ➕ key handover for DEK re-wrapping

#### 4.2.6 Client Feature Matrix

> **V1.1 revision**: the table below has been corrected against the actual code support as of 2026-10-26 (about 20 of the 56 cells in the V1.0 matrix did not match the code). Legend: ✅ core/complete ｜ ⚠️ simplified/limited ｜ ❌ not supported

| Feature | Mobile App | WeChat Mini Program | PC Web | Doctor side |
|------|:---:|:---:|:---:|:---:|
| Daily symptom diary | ✅ core | ✅ simplified | ❌ | ✅ view |
| Bowel movement record | ✅ core | ⚠️ simplified check-in includes bowel movement | ❌ | ✅ view |
| Injection/medication reminders | ✅ local notification | ⚠️ template pending | ❌ | ❌ |
| Flare warning | ✅ rule-based | ❌ | ❌ | ⚠️ simplified prompt |
| PDF upload and parsing | ⚠️ file selection (no camera) | ❌ | ✅ batch | ❌ |
| Lab data viewing | ✅ | ✅ | ⚠️ requires import | ✅ |
| Trend charts | ⚠️ single indicator | ⚠️ value list | ✅ complete | ❌ |
| Visit summary | ✅ view (no sharing) | ✅ share | ⚠️ print | ✅ view |
| Annual report | ✅ generate + year-over-year + share | ❌ | ❌ | ❌ |
| Community interaction | ✅ same-city/drug reviews | ❌ | ❌ | ❌ |
| Skill community | ⚠️ local cache | ❌ | ✅ manage + community | ❌ |
| Data export | ✅ CSV/JSON | ❌ | ✅ JSON/CSV/Excel | ⚠️ copy summary only |
| Surgery record | ✅ view | ❌ | ✅ edit | ❌ |
| Drug review | ✅ | ❌ | ❌ | ❌ |
| Examination report parsing | ❌ | ❌ | ❌ | ❌ |
| Review-pending queue / processed list | ❌ | ❌ | ❌ | ❌ |
| Vaccine and infection screening | ❌ | ❌ | ❌ | ❌ |
| Visit / hospitalization / emergency records | ❌ | ❌ | ❌ | ❌ |
| Nutrition (weight/BMI/special diet) | ❌ | ❌ | ❌ | ❌ |
| Medication monitoring list / medication change history | ❌ | ❌ | ❌ | ❌ |
| Warning rule table / to-do center | ⚠️ symptom rules only | ❌ | ❌ | ❌ |
| Unified timeline (nine-category sorting) | ⚠️ 8 categories | ❌ | ❌ | ❌ |

#### 4.2.7 Cross-Client Data Sync

> **V1.1 revision**: the V1.0 description of this section (real-time sync/optimistic locking/cross-client consistency) was the target design; the current implementation is a **manual ciphertext snapshot** mode, corrected here against reality.

**Sync strategy** (⚠️ current state):
- Local authority: the App treats the local SQLCipher database as its only authority, and core features have no login wall (`app_user_uuid` on-device identifier) ✅
- Cloud sync is an **optional, manually triggered** end-to-end ciphertext snapshot (passphrase-derived key; uploads/restores/deletes the cloud copy) ⚠️
- The WeChat Mini Program is mainly network-dependent, with local temporary storage for lightweight data such as check-ins ⚠️
- PC Web and App data are **not yet interoperable** (the Web side is a standalone localStorage data plane; only batch parsing and the Skill community go through the server) ❌

**Data consistency** (⚠️ current state vs target):
- Current state: snapshot-level `version`, the larger wins; restore is import-style, so a repeated restore duplicates data
- Target: record-level timestamp optimistic locking + same-device priority + an offline merge queue (**not implemented**)
- The server already has HLC (hybrid logical clock) fields and a deviceId marker (reserved for later merging) ➕
- Local default: `app_user_uuid`, **no login wall**; core features do not depend on an account ✅
- Cloud capabilities (sync/restore) are optional: phone number association ✅ (can be disassociated); WeChat OAuth ⚠️ is a placeholder only (a local marker), not wired up on the backend

#### 4.2.8 Development Priority

| Phase | Client | Timing | Description | Actual status (2026-10-26) |
|------|--------|------|------|------|
| P0 | Mobile App (Flutter cross-platform) | In sync with the MVP | Core product, carrying all high-frequency features | ✅ landed |
| P1 | WeChat Mini Program | MVP shell + features may be deferred | Customer-acquisition entry point; the MVP prioritizes the App | ✅ shell + 5 pages landed |
| P1 | PC Web | V1.0 phase | Deep analysis and data management | ✅ landed (6 pages) |
| P2 | Doctor-side Web | V2.0 phase | Doctor-patient collaboration | ✅ **landed ahead of schedule** (read-only view/advice/audit/revocation) |

### 4.3 Performance Requirements

> ⚠️ **V1.1 revision**: the following are design target values; the product currently has **no SLA/benchmark guarantee**, and each item is annotated against actual capability.

- PDF parsing response time < 5 seconds — ⚠️ reachable on the Skill fast lane (pure regex); the AI path is affected by the large model (default timeout 60s), so **there is no <5 s guarantee**. Related limits: 20MB per file + PDF magic-number validation, at most 4 pages of images sent to the model, queue concurrency defaulting to 2
- Trend chart rendering < 1 second — ⚠️ purely client-side local rendering, usually reachable, with no performance budget testing
- Data sync latency < 3 seconds — ⚠️ request/response style sync, with no latency metric guarantee

### 4.4 Usability

> ⚠️ **V1.1 revision**: two of the three items do not live up to their names.

- Large-font mode (for elderly patients) ✅ 1.25× global font size
- Simple mode (show only core indicators) ⚠️ currently only hides the home-page privacy banner; no content has been simplified
- Chinese/English switching ⚠️ the toggle switch and dictionary framework are ready, but **the UI copy has not yet been wired into the translation pipeline** (the current UI is written directly in Chinese); completing the i18n coverage is a to-do

### 4.5 Data Integrity Self-Check (🧩 the criteria come from the Skill; the product has yet to implement it)

**Feature description**: the settings page provides a "data health check" that checks record completeness against a fixed list, only flagging problems and never modifying data automatically.

| # | Check item | Criterion | Action when it fails |
|---|---|---|---|
| 1 | Version and revision records are consistent | The document/data version number matches the revision list | Prompt an upgrade |
| 2 | Core data tables exist | Lab, symptom, medication, and injection are readable | Prompt repair/reinstall |
| 3 | Extension modules exist | Visit/nutrition/vaccine/psychology/monitoring/change history (created on first use) | Prompt "to be created" |
| 4 | The review-pending queue is empty | No `pending` items | List the count and the entry point |
| 5 | Whether the next injection date has passed | Today ≤ next injection/appointment date | Trigger the injection overdue prompt (§2.11) |
| 6 | Whether a monitoring item is overdue | The enumerated frequency is due and not done (excluding `as_directed`) | Add to the to-do list |
| 7 | Whether the backup/export is complete | Export scope = restorable scope | Prompt "what you export is what you can restore" |
| 8 | The processed-PDF list is updated | Every file parsed this time has a status | Prompt a backfill |
| 9 | The medication change history matches the current medication | The final change state is compared drug by drug against the current regimen | List the differences |
| 10 | Dates are not in the future | Lab/examination/symptom/injection dates ≤ today | Send to review-pending |
| 11 | The reference-range source is labeled | Every indicator's `refSource` ∈ {pdf, mapping} | List the missing items |

> Current status: ❌ no self-check panel. The Skill-side "document self-check" is a maintenance process (manual verification after each update); once productized it corresponds to the "data health check" entry point. For implementation see worklist V13-41.

---

## 5. Extended Features (V2.0)

> **V1.1 overall revision**: Most capabilities in this chapter were **delivered early** (verified 2026-10); each section notes its current status.

### 5.1 Doctor-Patient Collaboration — ⚠️ Partially implemented (backend complete; patient app connected to the real API)
- After patient authorization, doctors can view the patient's self-managed data ✅ (authorization code + scope whitelist + minimum disclosure + DEK re-wrapping)
- Doctors can annotate advice ✅; **the patient app's advice/audit/authorization lists are connected to the real API (T5)**: empty-state/error degradation, honest "not synced locally" labeling; authorization revocation keyed by grantId (defect fixed)
- Automatic disease-course summary sync during remote consultations ⚠️ generated/copied on demand; no session-level automatic sync
- ➕ Authorization audit log, revocation/expiry validation, authorization-code rate limiting
- ❌ QR-code authorization (both ends use manual code entry), automatic practice-license verification

### 5.2 AI-Assisted Analysis — ⚠️ Rule-based version implemented
- Predicting disease activity trends from historical data ❌ not implemented (the current version describes trend direction and the 30/90-day averages)
- Abnormal-indicator alerts ⚠️ rule-based version: prompts for consecutive increases, consecutive bloody stool, a sudden increase in bowel movements, etc. (full rule table in §2.11; the copy contains no medical advice)
- Medication-effect evaluation (e.g. "CRP dropped 62% after combination therapy — the regimen is effective") ⚠️ before/after mean comparison (text version)
- ➕ Analysis entry page (AI/rule analysis); all are local pure functions with no cloud model

### 5.3 Parsing Skill Community — ✅ Mostly implemented
- After the user's first parse and confirmation → Skill auto-generated ✅ (server side; the App additionally keeps a local cache)
- When the user chooses to **publish to the community** → patients at the same hospital can use it directly ✅ (de-identification whitelist + value scanning + anonymous hashed identity; only rules are published, never the source text)
- Community Skills have a **rating and review** mechanism ✅ (one 1–5 rating + comment per user per template; sorted by composite score)
- When a hospital's format is updated, community members collaboratively update the Skill version ⚠️ the backend collaborative version-bump API exists; **client integration is pending** (republishing the same type for the same hospital auto-bumps the version)
- ❌ Contribution points/honor system (only usage-count statistics)
- ✅ Import/export (JSON on the Web side); ✅ Web admin entries (`/skills` + `/skill-community`)

**Community value**:
| Participant | Benefit |
|-------------|---------|
| First-time user | No need to wait for AI parsing — use a community Skill directly and get results in seconds |
| Skill contributor | Contribution points/honors; priority access to high-quality community Skills |
| Community as a whole | The more hospitals covered, the faster new users get started, creating a network effect |

**Hospital format coverage targets** (product goals; no coverage statistics yet):
- V1.0: Top 50 tertiary Grade-A hospitals (covering 80%+ of IBD patients)
- V2.0: Top 200 tertiary Grade-A hospitals
- Long term: all tertiary Grade-A hospitals nationwide + major secondary Grade-A hospitals

### 5.4 Patient Community — ⚠️ Partially implemented
- Anonymous peer communication ⚠️ same-city anonymous posts (pseudonymous; no precise location collected)
- Treatment-experience sharing ⚠️ drug-review community aggregation
- Care guide (IBD department information per hospital) ⚠️ static data for 8 hospitals
- ❌ Local groups, visit-process guides, medical-insurance policy sharing

### 5.5 Diet Management — ✅ Implemented (partly exceeds the PRD)
> **V1.3 boundary**: this section covers "diet and food-symptom association"; **the longitudinal nutrition-status record (weight/BMI/special diet stage) is a separate section, §2.9**, and nutrition-related labs are derived from the lab table rather than re-entered.

- IBD-specific recipe recommendations ⚠️ static recipe reference (one-tap record), not personalized recommendations
- Food-symptom association logging ✅ food-tag log (three meals) + **food × bowel-movement association observation analysis** (includes lag windows; non-causal; for reference only)
- Nutrition intake tracking ⚠️ coarse logging (calories/protein + 7-day average)
- ➕ Food dictionary picker, nutrition summary bar

---

## 6. Competitive Analysis

| Product | Strengths | Weaknesses |
|---------|-----------|------------|
| Dingxiang Doctor (丁香医生) | Large user base, rich content | No IBD-specific disease-course management features |
| WeDoctor (微医) | Convenient online consultations | Fragmented data management |
| MyCrohnsAndColitisTeam | Active IBD community | English only; no integration with Chinese hospital data |
| Hospital apps | Can view reports from one's own hospital | Data silos; no cross-hospital integration |

**This product's differentiating advantages**:
1. **IBD-specific**: designed for full-course management of Crohn's disease and ulcerative colitis
2. **Report parsing**: the AI + Skill dual-engine automatically parses hospital PDF lab reports, getting more accurate with use
3. **Injection management**: a biologic-specific injection scheduling and reminder system
4. **Full-course view**: a unified timeline of labs + imaging + endoscopy + medication + surgery + symptoms
5. **Visit support**: one-tap generation of a structured visit summary
6. **Symptom diary**: complete daily tracking of symptoms + bowel movements + sleep + stress, linked to lab indicators
7. **Flare warning**: a warning system based on symptom patterns and lab data (currently the rule-based version; the AI version is the target)

---

## 7. Milestone Plan

> **V1.1 revision**: Most V2.0 content was delivered early; the table below records the actual status.

| Stage | Timeline | Content | Actual status (2026-10-26) |
|-------|----------|---------|----------------------------|
| MVP | 2 months | Lab data management (manual entry + PDF parsing) + medication records + injection reminders + **daily symptom diary** | ✅ Complete (the symptom diary includes bloating [filled by T1]; injection reminders are local notifications and configurable [T4]) |
| V1.0 | 4 months | + examination/imaging management + disease-course timeline + trend charts + **bowel-movement records** | ✅ Complete (trend/timeline capability is weaker than designed; see §2.1.3/§2.4.1) |
| V1.5 | 6 months | + visit summary generation + annual report + data export + **flare warning** + **quality-of-life assessment** | ✅ Mostly complete (no PDF/DOCX export; warnings are the rule-based version; SF-36 uses simplified scoring) |
| V2.0 | 10 months | + doctor-patient collaboration + AI-assisted analysis + diet management + **drug-review community** + **same-city peers** | ✅ **Mostly delivered early** (see Chapter 5); gaps: AI confidence/prediction, QR-code authorization, collaborative version-bump UI, community points, local groups |

**Outstanding to-dos (V1.3, updated 2026-11-02; detailed breakdown in [PRD-v1.3-工作清单.md](PRD-v1.3-工作清单.md))**:

| # | To-do | Priority | Status |
|---|---|---|---|
| 1 | Push-delivery closed loop (FCM/vendor channel real-device verification) and real-device acceptance | P1 | **BLOCKED** (missing credentials/devices) |
| 2 | Trend-analysis enhancement (App multi-indicator/time range/medication nodes/**tiered threshold lines**) | P1 | T8 (the threshold-line semantics changed to tiered; see V13-04 / V13-39) |
| 3 | ~~Reminder-system completion~~ | — | ✅ Main body delivered (T4/T6); remaining: OBI video, automatic recheck-item suggestions (not doing for now due to compliance constraints) |
| 4 | i18n coverage, simple-mode completion | P1 | T15 |
| 5 | Timeline enhancement (visit/vaccine/nutrition/psychology events, detail view, export) | P1 | T9 + V13-23 / V13-38 |
| 6 | Cross-device sync upgrade (record-level merge, Web↔App interoperability) | P1 | T16 |
| 7 | Doctor-patient collaboration wrap-up: QR-code authorization, practice-license verification | P1 | To-do |
| 8 | ~~Known defect fixes~~ | — | ✅ All closed (P0 acceptance 2026-10-27) |
| 9 | Compliance wrap-up (DPIA/informed consent finalized by legal, first-launch consent integration) | P1 | To-do |
| 10 | **V1.3 new: indicator dictionary and wide-table semantics** (14 core + 26 optional; the wide table only adds, never deletes) | P0 | V13-07 / V13-08 |
| 11 | **V1.3 new: examination report parsing + activity_score + server-side Examination** | P0 | V13-12 / V13-18 / V13-27 |
| 12 | **V1.3 new: parse review/dedupe/processed list** | P0 | V13-15 / V13-16 / V13-17 |
| 13 | **V1.3 new: injection scheduling doctor's-order-first correction + nextAppointment** | P0 | V13-20 / V13-35 |
| 14 | **V1.3 new: symptoms add weight/body temperature/nocturnal symptoms/acute exacerbation** | P0 | V13-19 / V13-28 |
| 15 | **V1.3 new: six lightweight modules — visit/nutrition/vaccine/monitoring list/change history/psychology** | P1 | V13-21 / V13-29~34 |
| 16 | **V1.3 new: warning rule table + to-do center + data health check** | P0/P1 | V13-36 / V13-37 / V13-41 |

---

## 8. Risks and Mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| Inconsistent hospital PDF formats | Low parsing success rate | Prioritize adapting to the Top 10 tertiary Grade-A hospital formats; open custom templates |
| Low willingness of patients to enter data manually | Incomplete data | Rely mainly on automatic PDF parsing to lower the entry barrier |
| Medical-data compliance risk | Legal risk | Prioritize local data storage; cloud sync requires explicit authorization; add DPIA/authorization-process documents |
| Professional medical terminology barrier | Hard for users to understand | Provide plain-language explanations (e.g. "fecal calprotectin = a thermometer for intestinal inflammation") |
| Competitors following | Market competition | Go deep in the IBD vertical and build a data moat |
| Fluctuating AI parsing accuracy | Data quality | User confirmation step + Skill correction feedback + source-label traceability |

---

## 9. Appendix: V1.0 → V1.1 Major Revision List

> Complete evidence (file:line) is in the three audit reports under [docs/audit-evidence/](audit-evidence/).

| # | Section | V1.0 statement | V1.1 correction |
|---|--------|----------------|-----------------|
| 1 | §2.1.1 | The Skill template includes `check_fn` and supports cross-line extraction | `check_fn` not implemented (anomalies are judged by ref_range); `multiline` is stored but never executed |
| 2 | §2.1.1 | Three-way source labeling | The server has a three-value enum but confirm always writes `skill`, and the App has two tiers — there is distortion (known deviation) |
| 3 | §2.1.3 | Trends: multi-indicator overlay/time range/medication nodes/threshold lines/summary | Only PC Web has multi-indicator + time range; the App has single-indicator line charts; nodes/threshold lines/summary text not implemented |
| 4 | §2.2.3 | Induction/maintenance dual frequency, automatic postponement after a delay, configurable reminder days | Dual frequency not implemented (the protocol is defined); no automatic postponement; the lead days are constants |
| 5 | §2.3 | Full surgery fields + schematic | Entry has only 6 fields; intraoperative/postoperative scores, attachments, and schematics not implemented |
| 6 | §2.4.1 | Timeline year/month zoom, detail, PDF export | Only type filtering; disease/adverse-reaction events missing; no zoom/detail/PDF |
| 7 | §2.5 | "Push reminders" for injections/rechecks/medication | Only injection local notifications (a single one 3 days ahead); recheck/medication reminders not implemented; FCM pending verification |
| 8 | §2.6.2 | The note "temporary manual implementation; year-over-year/summary pending" | **The note is outdated**: automatic construction of the most recent complete year + year-over-year + examination/surgery summaries are implemented |
| 9 | §2.7.1 | The symptom diary includes bloating | Bloating not implemented (the `bloating` column was mistakenly written with fatigue values — a column defect) |
| 10 | §2.7.3 | Three-tier "AI-assisted judgment" warning | Three-tier rule-engine warning (AI/historical patterns/fever condition/summary outbound not implemented) |
| 11 | §2.7.4 | The standard SF-36 instrument | Simplified 0–4 scoring + self-computed 8 domain scores (not the original weights/norms) |
| 12 | §3 | LabResult.source has two values; FlareAssessment is a complete entity | source has three values; FlareAssessment is not persisted and has no aiConfidence |
| 13 | §3 | Server-side Examination/Surgery entities | Only client-side local storage; no server-side entity/API |
| 14 | §4.1 | Export JSON/PDF/DOCX | JSON/CSV/Excel + browser print; PDF generation and DOCX not implemented |
| 15 | §4.2.5 | Doctor "practice-license verification", QR-code authorization | Self-entered license number + manual review; authorization codes work, QR codes not implemented |
| 16 | §4.2.6 | Function matrix of about 20 cells | Corrected against the actual code (Web lacks diary/bowel movements/warnings/annual report; the doctor app lacks charts/annual report/export/surgery/drug reviews; the App's annual report and export are actually ✅) |
| 17 | §4.2.7 | Real-time sync + optimistic locking + cross-device consistency | Manual ciphertext snapshots (higher version wins); Web↔App not interoperable; WeChat OAuth is a placeholder |
| 18 | §4.3 | Performance targets such as parsing <5s | All are targets with no guarantee; the AI path defaults to a 60s timeout |
| 19 | §4.4 | Simple mode, Chinese/English switching | Simple mode only hides the privacy banner; the i18n dictionary is ready but not wired into the UI |
| 20 | §5 | V2.0 extensions (doctor-patient/AI/community/diet) | Mostly delivered early; each section's current status is detailed (§5.1–5.5) |
| 21 | Whole document | — | ➕ Records capabilities that exceed the PRD: delete-after-use, SF-36 domain-score trends, MiniQoL, food × bowel-movement association, medication check-in, audit logs, wrappedDek, DPoP-lite, rate limiting/CORS/de-identification, etc. |

### V1.1 → V1.2 Revision List (P0 batch T1–T7, 2026-10-27)

| # | Section | V1.1 statement | V1.2 correction |
|---|--------|----------------|-----------------|
| 1 | §2.1.1 | source labeling distortion (to be fixed) | ✅ Fixed (T2): confirm writes `skill\|ai` per the real engine, the App has three tiers, old data is not back-filled |
| 2 | §2.1.1 | The App Skill cache is "write-only" | ✅ Closed out (T3): .txt fast path/clearing/invalidation |
| 3 | §2.2.3/§2.5.1 | Reminder days are constants with no configuration entry | ✅ Multiple lead times configurable (same day/1/2/3/7, T4) |
| 4 | §2.5 | Medication/recheck/same-day document reminders not implemented | ✅ All three delivered (T6: de-identified copy, unified scheduling, default compatibility) |
| 5 | §2.7.1 | Bloating ❌ (bloating defect to be fixed) | ✅ Implemented (T1); historical dirty values migrated to null + flagged (T1.1 semantics B + compensation script) |
| 6 | §3.2 | source labeling too narrow/distorted | ✅ Three values truthfully; ➕ ParseJob.engine field (T2, nullable migration) |
| 7 | §4.1 | DPIA/authorization documents "not provided in the current repository" | Templates are in the repo under `docs/compliance/` (⛔ legal finalization pending); the statement is 5 pages and visible; security-checklist (T7) |
| 8 | §5.1 | The patient app UI is a skeleton (demo data) | ✅ Connected to the real API (T5): advice/audit/authorization lists, revoke fix, honest degradation |
| 9 | §7 | 8 outstanding to-dos | #3/#7/#8 updated to partially/fully complete; added #9 compliance wrap-up; P0 acceptance signed off by the user on 2026-10-27 |

---

### V1.2 → V1.3 Revision List (Skill v1.4.1 alignment, 2026-11-02)

| # | Section | V1.2 statement | V1.3 correction |
|---|---|---|---|
| 1 | Document header | Three-tier status legend | Five tiers (added 🧩 Skill side validated, product not implemented) + three hard constraints |
| 2 | §1.5 (new) | No global boundary section | Record only/remind only/describe trends only; no diagnosis, no advice, no rewriting doctor's orders; three fact tiers |
| 3 | §2.1.1 | "Lab/examination report PDF" written as one | Split into lab (✅) and examination (🧩); four-level date priority + `date_source`; template adds `ref_source/value_operator/qualitative`; matching exclusion rules added |
| 4 | §2.1.3 | FCP `<200` as the reference range, "gold standard", "200 remission line" | Report reference range + tiered reference (≤50/50–150/>150, AGA scenarios); "gold standard/remission line" removed; reference lines carry a source label |
| 5 | §2.1.4 | Scores as free text; IBUS-SAS "not supported" | Six-value type enum; `activity_score` (score_type/value/raw); SES-CD 0–56 semantics; Limberg 0–3 blood-flow grading; IBUS-SAS tiered status; merge/split rules |
| 6 | §2.1.5–2.1.7 (new) | None | Examination PDF parsing flow; review queue/processed list/dedupe key; indicator dictionary (14+26) and matching rules |
| 7 | §2.2.3 | "Automatically adjust subsequent schedules after a delay ❌ not implemented" | Changed to a design boundary (doctor's order first, no automatic postponement, +56 days is reference validation only); added `nextAppointment`; per-end labeling (the server has implemented mechanical postponement, the App is not connected); maintenance dose 180 or 360mg |
| 8 | §2.2.4–2.2.5 (new) | None | Medication monitoring list (frequency enum; `as_directed` is not judged overdue); medication change history (seven-value enum) |
| 9 | §2.4.1 | The timeline lacks types and has no ordering/window rules | Unified timeline: single, incremental, rolling 12 months, nine-type ordering; missing event types filled in |
| 10 | §2.6.1 | Limberg/SES-CD as standalone trends | Comprehensive ultrasound assessment (Limberg must be combined with BWT/tiering); SES-CD displayed per 0–56 and literature grading; thresholds carry source labels |
| 11 | §2.7.1 | Record items "all implemented" | Existing items ✅; added weight/body temperature/nocturnal symptoms/acute exacerbation (❌ to be implemented) |
| 12 | §2.7.3 | The warning "recommend rechecking CRP + calprotectin soon" | Advice removed from the prompt; the rule table moved to §2.11 |
| 13 | §2.7.4 | SF-36 "simplified"; IBDQ "short form, 10 items" | SF-36 non-licensed simplified version (domain mapping/anchors/no PCS-MCS; not comparable with standard scores); short-form IBDQ 1–5/10–50 (not SIBDQ; not interchangeable); added PHQ-2/GAD-2 |
| 14 | §2.8–2.11 (new) | None | Visits/inpatient/emergency; nutrition status; vaccination and infection screening; warning rule table and to-do center |
| 15 | §3.1 | LabResult nests items; Examination has a single score; Injection has no next* | Long-table + wide-table semantics and traceability fields; activityScore/reportPath/mergeRule; nextAppointment/scheduleRule/rescheduleLog; 10 new entities; SymptomDiary adds 4 fields |
| 16 | §3.2 | Only "implementation differences" | Added the "Skill side" column; server-side examination/surgery upgraded to a P0 blocker |
| 17 | §4.1 | Delete-after-use/export | Added archive traceability, examination-type retention policy, backup scope, and recovery isomorphism |
| 18 | §4.5 (new) | None | 11-item data-integrity self-check (productized "data health check") |
| 19 | §4.2.6 | Function matrix | Added 10 rows (examination parsing/review/vaccine/visit/nutrition/monitoring/change history/warning rules/to-dos/unified timeline) |
| 20 | §5.2/§5.5 | Warning copy contains advice; diet and nutrition written together | Advice removed and §2.11 referenced; diet vs nutrition-status boundary |
| 21 | §7 | 9 outstanding to-dos | Added seven groups of V1.3 to-dos (indicator dictionary/examination parsing/dedupe/injection correction/symptom fields/six modules/rules and self-check) |
| 22 | §2.2.3/§3.1 | Injections did not record the deviation reason (user supplement, 2026-11-02) | When the actual date differs from the planned/appointment date by ≥1 day, **optionally** add a deviation reason (7-value enum) and a note; not mandatory and does not block; the system computes the deviation days; the doctor's order is not changed on this basis; the data self-check remains 11 items |

### Appendix B: Skill v1.4.1 Capability Mapping Table

> Source: the personal disease-course management Skill `crohns-lab-tracker` v1.4.1 (version records 1.0.0–1.4.1). Used to explain the provenance of the "🧩 product not implemented" entries; a Skill is a personally maintained process and does not equal a product requirement — productization must be accepted against this PRD.

| Capability | Skill version | Skill-side validation status | Productization status | Corresponding section |
|---|---|---|---|---|
| Lab parsing (date priority, CRP cross-line, medical-record-number filtering, reference-range priority, matching exclusion) | 1.2.0 / 1.4.0 / 1.4.1 | ✅ Validated | ✅ Partial (server lab pipeline) / ⚠️ exclusion rules pending | §2.1.1 §2.1.7 |
| Indicator dictionary (14 core + 26 optional) and wide-table semantics | 1.3.0 / 1.3.1 / 1.4.0 | ✅ Validated | ❌ Pending productization | §2.1.3 §2.1.7 |
| Examination PDF parsing (type/date/merge-split/activity_score) | 1.2.0 / 1.4.0 | ✅ Parsing trial run passed | ❌ Pending productization (parsing only, not written) | §2.1.4 §2.1.5 |
| Review queue / processed list / dedupe key | 1.1.0 / 1.2.1 / 1.4.1 | ✅ Validated | ❌ Pending productization | §2.1.6 |
| Symptom diary (including weight/fever/acute exacerbation) | 1.1.0 | ✅ Validated | ⚠️ Existing fields ✅; 4 new items ❌ | §2.7.1 |
| Medication monitoring list (frequency enum) | 1.1.0 | ✅ Validated | ❌ Pending productization | §2.2.4 |
| Medication change history (seven types) | 1.1.0 / 1.3.0 | ✅ Validated | ❌ Pending productization | §2.2.5 |
| Injection scheduling doctor's-order-first rule | 1.0.0 / 1.1.0 | ✅ Validated | ⚠️ The current implementation is the opposite (server-side mechanical postponement) | §2.2.3 |
| Visit/inpatient/emergency records | 1.1.0 | ✅ Validated | ❌ Pending productization | §2.8 |
| Nutrition-status record | 1.1.0 | ✅ Validated | ❌ Pending productization | §2.9 |
| Vaccination and infection screening | 1.1.0 | ✅ Validated | ❌ Pending productization | §2.10 |
| Lightweight psychological screening (PHQ-2/GAD-2) | 1.1.0 | ✅ Validated | ❌ Pending productization | §2.7.4 |
| Warning rule table and to-dos | 1.1.0 / 1.4.1 | ✅ Validated | ⚠️ Only 3 symptom-rule categories | §2.11 |
| Unified timeline | 1.3.0 / 1.3.1 | ✅ Validated | ⚠️ 8 runtime-aggregated types | §2.4.1 |
| Data-integrity self-check | 1.3.0 | ✅ Validated (documented process) | ❌ Pending productization (data health check) | §4.5 |
| Backup specification | 1.1.0 / 1.3.1 | ✅ Validated (md files) | ⚠️ Export capability exists, scope incomplete | §4.1 |

---

> **Document version**: V1.3 (Skill v1.4.1 alignment revision)
> **Revision date**: 2026-11-02
> **Data sources**: Designed based on the real-world disease-course management experience of Crohn's disease patients; Skill semantics come from `crohns-lab-tracker` v1.4.1; medical standard citations are in [audit-evidence/v13-medical-evidence.md](audit-evidence/v13-medical-evidence.md); implementation status comes from the code audit ([audit-evidence/v13-code-evidence.md](audit-evidence/v13-code-evidence.md)); the comparison analysis is in [IBD-PRD-Skill对照分析-v1.4.1-vs-v1.2.md](IBD-PRD-Skill对照分析-v1.4.1-vs-v1.2.md).
> **Reference disease-course span**: diagnosed 2022.12 → current 2026.09, covering 5 drug regimens, 1 surgery, 44 lab tests, 14 imaging examinations, 2 endoscopies
> **English version**: Complete — aligned section-by-section with the Chinese V1.3 final draft (see work list V13-43).
