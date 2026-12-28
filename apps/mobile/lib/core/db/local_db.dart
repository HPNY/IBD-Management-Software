import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../lab/lab_wide.dart';
import '../exam/exam_type.dart';
import 'db_key_service.dart';

/// 数据质量标记位（`symptom_diaries.data_flags`，位掩码）。
///
/// bit0（[kDataFlagBloatingReset]）：该行 `bloating` 曾因历史缺陷被误写为
/// 疲劳值副本（见 v10 迁移），迁移已将其置空。原值未丢失（等同同行
/// `fatigue`）。用户重新录入真实腹胀值后，保存时自动清除该标记。
const kDataFlagBloatingReset = 1;

/// 本地权威库（SQLCipher 全库加密）。
/// 密钥在 Keystore/Keychain，不在 SharedPreferences。
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  static const dbFileName = 'ibders_local.db';

  /// V13-41：当前库结构版本。`PRAGMA user_version` 应等于该值；
  /// 「数据体检」第 1 项据此判定是否需要升级。改动迁移时请同步 +1。
  ///
  /// v33：M-27.1（任务 A2）新增 9 张**内容表**（食谱字典库），纯新增、可回滚。
  static const int schemaVersion = 33;

  Database? _db;
  Future<Database>? _opening;

  /// 单飞：首页/打卡/注射等 Tab 并发读库时只打开一次，避免首启迁移竞态。
  Future<Database> get database {
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return Future<Database>.value(existing);
    }
    return _opening ??= _open();
  }

  /// V13-17：当前已打开的库（未打开返回 null）。
  ///
  /// 给「顺路查一下」的路径用（记录级去重）：库里还没打开时直接跳过查询，
  /// 不要为了去重去触发一次打开——那会让写入等待迁移完成。
  Database? get openedDatabase {
    final db = _db;
    return (db != null && db.isOpen) ? db : null;
  }

  /// U16：重建本地库。关闭连接、删除库文件（含 -wal/-shm）、丢弃密钥。
  /// 这是不可逆操作，只应在库无法打开、且用户明确同意后调用。
  Future<void> resetLocalDb() async {
    try {
      await _db?.close();
    } catch (_) {
      // 库本来就打不开，关闭失败可忽略
    }
    _db = null;
    _opening = null;
    final dir = await getApplicationDocumentsDirectory();
    for (final name in <String>[
      dbFileName,
      '$dbFileName-wal',
      '$dbFileName-shm',
    ]) {
      final f = File(p.join(dir.path, name));
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {
          // 单文件删不掉不阻断其余步骤
        }
      }
    }
    await DbKeyService.instance.clearKey();
  }

  Future<Database> _open() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = p.join(dir.path, dbFileName);
      final key = await DbKeyService.instance.getOrCreateKey();
      final password = 'x${_toHex(key)}';

      await _migratePlainToCipherIfNeeded(path, password);

      final db = await openDatabase(
        path,
        password: password,
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, v) async {
          await _onCreate(db, v);
          await _onUpgrade(db, 1, v);
        },
        onUpgrade: _onUpgrade,
      );
      _db = db;
      return db;
    } catch (e) {
      _opening = null;
      rethrow;
    }
  }

  static String _toHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// 旧版本明文库 → SQLCipher：导出到临时加密库再替换文件。
  Future<void> _migratePlainToCipherIfNeeded(
    String path,
    String password,
  ) async {
    final file = File(path);
    if (!await file.exists()) return;

    // 空文件：上次中断的残留，删掉让加密打开走 onCreate。
    final len = await file.length();
    if (len == 0) {
      await file.delete();
      return;
    }

    final tmp = '$path.cipher_mig';
    if (await File(tmp).exists()) await File(tmp).delete();

    Database? plain;
    try {
      plain = await openDatabase(path);
    } catch (_) {
      // 已是加密或损坏，走正常加密打开。
      // C2：旧版本迁移可能残留明文全库副本，这里主动清理，避免永久留存。
      await deleteLegacyPlainBackup(path);
      return;
    }

    try {
      // 能无密码打开说明是明文库 → ATTACH 加密库并复制
      if (await File(tmp).exists()) await File(tmp).delete();
      await plain.execute("ATTACH DATABASE '$tmp' AS enc KEY '$password'");
      // sqflite 的 execute 不接受 SELECT；sqlcipher_export 必须走 rawQuery。
      await plain.rawQuery("SELECT sqlcipher_export('enc')");
      // sqlcipher_export 不会带上 user_version；不拷贝会导致 onCreate 重复建表。
      final verRows = await plain.rawQuery('PRAGMA user_version');
      final ver =
          (verRows.isEmpty ? 0 : (verRows.first.values.first as int? ?? 0));
      await plain.execute('PRAGMA enc.user_version = $ver');
      await plain.execute('DETACH DATABASE enc');
      await plain.close();
      plain = null;

      // C2：不再保留 .plain.bak。加密副本 rename 失败时原明文库仍在原位，
      // 因此无需额外明文备份；成功后立即用密文替换。
      await deleteLegacyPlainBackup(path);
      await File(tmp).rename(path);
    } catch (_) {
      if (await File(tmp).exists()) {
        await File(tmp).delete();
      }
      rethrow;
    } finally {
      if (plain != null && plain.isOpen) {
        await plain.close();
      }
    }
  }

  /// C2：删除旧版迁移残留的明文全库副本（`<db>.plain.bak`）。
  /// 单独暴露以便测试；幂等，不存在时直接返回。
  @visibleForTesting
  static Future<void> deleteLegacyPlainBackup(String dbPath) async {
    final stale = File('$dbPath.plain.bak');
    if (await stale.exists()) {
      await stale.delete();
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS labs (
        id TEXT PRIMARY KEY,
        date TEXT NOT NULL,
        hospital TEXT,
        source TEXT NOT NULL DEFAULT 'manual',
        -- V13-24：日期来源（样本号/采集日期/报告时间/文件名/手工），空=未记录
        date_source TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lab_items (
        id TEXT PRIMARY KEY,
        lab_id TEXT NOT NULL REFERENCES labs(id) ON DELETE CASCADE,
        name_norm TEXT NOT NULL,
        name_raw TEXT NOT NULL,
        -- V13-10：值语义。带运算符（>1800）或定性（阴性）时 value 为空，
        -- 原文/运算符/定性标记另列保存，绝不做数值比较。
        value REAL,
        unit TEXT,
        ref_min REAL,
        ref_max REAL,
        flag TEXT,
        -- V13-09：参考范围来源（pdf=报告原文 / mapping=映射表）与原文区间文本
        ref_source TEXT NOT NULL DEFAULT 'mapping',
        ref_text TEXT,
        -- V13-10：原文与值语义
        value_text TEXT,
        value_operator TEXT NOT NULL DEFAULT '',
        value_qualitative INTEGER NOT NULL DEFAULT 0,
        -- V13-11：解析追溯。解析引擎未给时为 NULL（旧数据不猜测），
        -- 界面显示「未记录」而不是 0。
        confidence REAL,
        aliases_hit TEXT,
        source_pdf TEXT,
        -- V13-11：保存时是否被人工改动（准确率口径的分子/分母依据）
        corrected INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _createParseSkillStatsTable(db);
    // V13-15：解析待核对队列（解析失败/关键字段缺失时进入）。
    await ensureParseReviewQueueTable(db);
    // V13-16：已处理 PDF 清单（「用完即删」只删原件，不删本表）。
    await ensureProcessedPdfLogTable(db);
    // V13-21：记录型实体（就诊/疫苗与感染筛查/营养/心理）。
    await ensureRecordTables(db);
    // V13-22：用药变更史（七类）+ 用药监测清单（频率枚举）。
    await ensureMedicationHistoryTables(db);
    // V13-23：统一时间轴事件表（九类事件 + 排序权重，增量追加）。
    await ensureTimelineEventTable(db);
    // V13-37：待办中心（规则命中落待办，完成留痕，按事件去重）。
    await ensureTodoTable(db);
    // R14-02：疾病事件（确诊/复发/并发症），进时间轴。
    await ensureDiseaseEventTable(db);
    // R14-11：发作预警评估记录（时间/级别/触发项 + 摘要复制）。
    await ensureFlareAssessmentTable(db);
    // M-27.1（A2）：食谱字典库内容表（离线只读，无用户数据）。
    await ensureRecipeContentTables(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS medications (
        id TEXT PRIMARY KEY,
        drug_name TEXT NOT NULL,
        brand_name TEXT,
        category TEXT,
        dosage TEXT NOT NULL,
        frequency TEXT NOT NULL,
        route TEXT NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT,
        status TEXT NOT NULL DEFAULT 'active',
        reason TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS adverse_events (
        id TEXT PRIMARY KEY,
        medication_id TEXT NOT NULL REFERENCES medications(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        severity TEXT NOT NULL DEFAULT 'mild',
        occurred_at TEXT NOT NULL,
        notes TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS injections (
        id TEXT PRIMARY KEY,
        drug TEXT NOT NULL,
        planned_date TEXT NOT NULL,
        actual_date TEXT,
        phase TEXT NOT NULL,
        dose TEXT NOT NULL,
        route TEXT NOT NULL,
        week_number INTEGER NOT NULL,
        notes TEXT,
        -- V13-20：注射排期医嘱/预约优先（PRD §2.2.3）。
        -- next_appointment 存在时它就是下次注射日期，产品不改写医嘱；
        -- 上次实际日期 + 56 天只作参考值，冲突时只提示「参考位移 N 天」。
        next_appointment TEXT,
        schedule_rule TEXT NOT NULL DEFAULT '',
        -- 偏差字段：系统只读计算，不据此改医嘱（理由/备注在 V13-44 填写）。
        deviation_days INTEGER,
        deviation_reason TEXT,
        deviation_note TEXT,
        reschedule_log TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS symptom_diaries (
        id TEXT PRIMARY KEY,
        date TEXT NOT NULL UNIQUE,
        pain_level INTEGER,
        diarrhea_count INTEGER,
        stool_type INTEGER,
        bloody_stool TEXT,
        bloating INTEGER,
        fatigue INTEGER,
        nausea INTEGER,
        overall_feeling TEXT,
        -- V13-19：体重 / 体温 / 急性加重 / 夜间症状（PRD §2.7.1 新增 4 项）。
        -- 未记录的日记留 NULL，不把默认值当成真实测量。
        weight_kg REAL,
        fever_c REAL,
        flare_flag INTEGER,
        nocturnal_symptom INTEGER
      )
    ''');
    await _createLabWideTables(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS parse_jobs (
        id TEXT PRIMARY KEY,
        object_key TEXT,
        hospital_hint TEXT,
        report_type TEXT,
        status TEXT NOT NULL,
        items_json TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// v2：排便细表、检查/手术
  Future<void> _onUpgrade(Database db, int from, int to) async {
    if (from < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS bathroom_records (
          id TEXT PRIMARY KEY,
          date TEXT NOT NULL,
          time TEXT,
          stool_type INTEGER,
          urgency INTEGER,
          blood INTEGER,
          mucus INTEGER,
          notes TEXT
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS exams (
          id TEXT PRIMARY KEY,
          date TEXT NOT NULL,
         type TEXT NOT NULL,
          -- V13-14：六值类型编码（肠镜/MRI小肠造影/CTE/病理/超声彩超/其他）。
          -- type 仍存报告原名称，原值留档可查；本列只做统计与筛选。
          type_code TEXT NOT NULL DEFAULT '',
         body_part TEXT,
          findings TEXT,
          diagnosis TEXT,
          score TEXT,
          -- V13-12：评分三拆（score 保留兼容，不再作为唯一数据源）。
          score_type TEXT NOT NULL DEFAULT '',
          score_value REAL,
          score_raw TEXT,
          score_table_version TEXT,
          -- V13-18：报告索引 + 服务端同步标记。
          -- report_path 只存索引（对象键/相对路径）；原件按「用完即删」
          -- 删除后索引保留，因此这里绝不存二进制。
          report_path TEXT,
          -- 服务端 exams.id；为空表示尚未推送（断网时先入本机）。
          server_id TEXT,
          synced_at TEXT,
          comparison TEXT,
          -- V13-27：备注。同一报告单含多个检查项目时列全部项目名
          -- （PRD §2.1.4：合并 1 条、备注列项目，不按项目拆条）。
          note TEXT,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS surgeries (
          id TEXT PRIMARY KEY,
          date TEXT NOT NULL,
          type TEXT,
          body_part TEXT,
          findings TEXT,
          procedure TEXT,
          resected_length_cm REAL,
          anastomosis TEXT,
          surgeon TEXT,
          notes TEXT
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_bath_date ON bathroom_records (date)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_exam_date ON exams (date)',
      );
    }
    if (from < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS quality_surveys (
          id TEXT PRIMARY KEY,
          date TEXT NOT NULL,
          kind TEXT NOT NULL,
          total INTEGER NOT NULL,
          detail_json TEXT,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_qol_date ON quality_surveys (date)',
      );
    }
    if (from < 4) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS medication_checkins (
          id TEXT PRIMARY KEY,
          medication_id TEXT NOT NULL,
          date TEXT NOT NULL,
          slot TEXT NOT NULL,
          taken_at TEXT,
          created_at TEXT NOT NULL,
          UNIQUE(medication_id, date, slot)
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_med_ck_date ON medication_checkins (date)',
      );
    }
    if (from < 5) {
      // 打卡补齐排便细表字段，避免重复填写
      await _addColumnIfMissing(db, 'symptom_diaries', 'urgency', 'INTEGER');
      await _addColumnIfMissing(db, 'symptom_diaries', 'mucus', 'INTEGER');
      await _addColumnIfMissing(
          db, 'symptom_diaries', 'bowel_count', 'INTEGER');
      // source: manual=细表手记, checkin=打卡同步；daily_count=当日累计次数
      await _addColumnIfMissing(
        db,
        'bathroom_records',
        'source',
        "TEXT NOT NULL DEFAULT 'manual'",
      );
      await _addColumnIfMissing(
          db, 'bathroom_records', 'daily_count', 'INTEGER');
      await _addColumnIfMissing(
        db,
        'bathroom_records',
        'diarrhea_count',
        'INTEGER',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_bath_source ON bathroom_records (source)',
      );
    }
    if (from < 6) {
      // G2/G4：日记补全（溃疡/关节/自定义）+ 睡眠/压力每日打卡
      await _addColumnIfMissing(db, 'symptom_diaries', 'oral_ulcer', 'INTEGER');
      await _addColumnIfMissing(db, 'symptom_diaries', 'joint_pain', 'INTEGER');
      await _addColumnIfMissing(
        db,
        'symptom_diaries',
        'joint_pain_site',
        'TEXT',
      );
      await _addColumnIfMissing(db, 'symptom_diaries', 'custom_items', 'TEXT');
      await _addColumnIfMissing(db, 'symptom_diaries', 'sleep_hours', 'REAL');
      await _addColumnIfMissing(
        db,
        'symptom_diaries',
        'sleep_quality',
        'INTEGER',
      );
      await _addColumnIfMissing(
        db,
        'symptom_diaries',
        'sleep_insomnia',
        'INTEGER',
      );
      await _addColumnIfMissing(
          db, 'symptom_diaries', 'night_wakes', 'INTEGER');
      await _addColumnIfMissing(
          db, 'symptom_diaries', 'stress_level', 'INTEGER');
      await _addColumnIfMissing(db, 'symptom_diaries', 'stress_source', 'TEXT');
    }
    if (from < 7) {
      // G6：食物标签日志（关联分析入口）
      await db.execute('''
        CREATE TABLE IF NOT EXISTS food_logs (
          id TEXT PRIMARY KEY,
          date TEXT NOT NULL,
          meal TEXT,
          foods TEXT NOT NULL,
          created_at TEXT
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_food_logs_date ON food_logs (date)',
      );
    }
    if (from < 8) {
      // D1：营养粗记可空列
      await _addColumnIfMissing(db, 'food_logs', 'calories', 'REAL');
      await _addColumnIfMissing(db, 'food_logs', 'protein_g', 'REAL');
    }
    if (from < 9) {
      // D2：药物评价（本地，可匿名上云）
      await db.execute('''
        CREATE TABLE IF NOT EXISTS drug_reviews (
          id TEXT PRIMARY KEY,
          drug_name TEXT NOT NULL,
          ibd_type TEXT,
          efficacy INTEGER NOT NULL,
          se_side_effect INTEGER NOT NULL,
          side_effect_types TEXT,
          still_using INTEGER,
          comment TEXT,
          uploaded INTEGER NOT NULL DEFAULT 0,
          created_at TEXT
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_drug_reviews_drug ON drug_reviews (drug_name)',
      );
    }
    if (from < 10) {
      // T1：修复 bloating 历史缺陷。
      // 缺陷：symptom_page 旧代码保存时写 `bloating: _fatigue.round()`（dd2e519 起），
      // 即所有非空 bloating 均为同行 fatigue 的副本，从未有合法腹胀值入库
      // （此前版本不写该列）。迁移按「置空 + 标记」修复，不静默覆盖：
      // - 置空 bloating（原值等同 fatigue，信息无损）；
      // - data_flags bit0 标记该行曾被修复，UI 提示用户可补录；
      // - fatigue 等其余字段一律不动。
      // 幂等：UPDATE 条件为 `bloating IS NOT NULL`，重入无副作用。
      // 补偿/回退脚本：docs/migrations/local-db-v10-compensation.sql
      // （按标记行从同行 fatigue 还原副本值，亦幂等）。
      await _addColumnIfMissing(
        db,
        'symptom_diaries',
        'data_flags',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute('''
        UPDATE symptom_diaries
        SET bloating = NULL,
            data_flags = COALESCE(data_flags, 0) | $kDataFlagBloatingReset
        WHERE bloating IS NOT NULL
      ''');
    }
    if (from < 11) {
      // V13-08：检验长表 → 宽表（解析中间态 + 存储）。
      // 长表 lab_items 保持逐条明细；新增 lab_wide 每份报告一行，
      // 指标列 = 核心 14 ∪ 历史出现过的可选指标，列只增不删、未测留空。
      // 列登记表 lab_metric_columns 记录 code→列名映射，重解析不重复加列。
      // 历史数据按长表回填（rebuildAll 幂等），旧行缺列自然为 NULL。
      await _createLabWideTables(db);
      await LabWideWriter.rebuildAll(db);
    }
    if (from < 12) {
      // V13-09：参考范围来源优先级（PDF 原文 > 映射表）。
      // 新增 ref_source / ref_text 两列，历史行按默认值 'mapping' 保留，
      // 不回填、不猜测——旧数据无法证明其参考范围来自报告原文。
      await addLabItemRefSourceColumns(db);
    }
    if (from < 13) {
      // V13-10：值语义（运算符 / 定性原文）。
      // value 由 NOT NULL 改为可空（`>1800` 只存原文与运算符），新增
      // value_text / value_operator / value_qualitative 三列。
      // 历史行数值原样保留、原文按数值回填，不改动任何既有数值。
      await rebuildLabItemsWithValueSemantics(db);
    }
    if (from < 14) {
      // V13-11：解析追溯字段（confidence/aliasesHit/sourcePdf）与
      // 准确率口径（corrected 标记 + parse_skill_stats 聚合表）。
      // 历史行新列留空（NULL/0），不推测置信度。
      await addLabTraceColumns(db);
    }
    if (from < 15) {
      // V13-12：检查活动度评分三拆（score_type / score_value / score_raw）。
      // 历史行 score_raw 原样复制旧 score，score_type 按原文关键词推断，
      // 旧 score 列保留不动（兼容旧版本读取）。
      await addExamScoreColumns(db);
    }
    if (from < 16) {
      // V13-14：检查类型六值编码。历史行用关键词映射从原 type 回填
      // （CT/X光/胶囊内镜 → other），type 原值一字不动。
      await addExamTypeCodeColumn(db);
    }
    if (from < 17) {
      // V13-15：解析待核对队列表（纯新增表，不动既有数据）。
      await ensureParseReviewQueueTable(db);
    }
    if (from < 18) {
      // V13-16：已处理 PDF 清单（纯新增表，不动既有数据）。
      await ensureProcessedPdfLogTable(db);
    }
    if (from < 19) {
      // V13-18：检查记录服务端化（报告索引 + 同步标记），纯新增列。
      await addExamSyncColumns(db);
    }
    if (from < 21) {
      // V13-20：注射记录补下次预约/排期规则/偏差字段，纯新增列。
      // 旧数据 schedule_rule 为空即「未设预约」，读取时回退旧计算。
      await addInjectionScheduleColumns(db);
    }
    if (from < 20) {
      // V13-19：每日症状日记补体重/体温/急性加重/夜间症状，纯新增列；
      // 历史日记新列留 NULL（不臆造测量值），体温作为 Flare 🔴 输入。
      await addSymptomWellnessColumns(db);
    }
    if (from < 22) {
      // V13-21：记录型实体（就诊/疫苗与感染筛查/营养/心理）纯新增表，
      // 不触碰任何既有表与数据。
      await ensureRecordTables(db);
    }
    if (from < 23) {
      // V13-22：用药变更史与用药监测清单，纯新增表；
      // 既有 medications 表一字不动（变更史与「当前用药」分开存）。
      await ensureMedicationHistoryTables(db);
    }
    if (from < 24) {
      // V13-23：统一时间轴事件表，纯新增表；旧库首次打开后由
      // TimelineEventRepository.syncIncremental() 增量补齐历史事件。
      await ensureTimelineEventTable(db);
    }
    if (from < 25) {
      // V13-24：检验记录补日期来源（样本号/采集日期/报告时间/文件名/手工），
      // 纯新增列；旧记录留空即「来源未记录」，不影响既有查询与展示。
      await addLabDateSourceColumn(db);
    }
    if (from < 26) {
      // V13-27：检查记录补备注列（同一报告单多项目合并时列全部项目名），
      // 纯新增列；旧记录留空即「无备注」，不影响既有查询与展示。
      await addExamNoteColumn(db);
    }
    if (from < 27) {
      // V13-30：用药变更补 legacy_code（服务端旧编码原值留档），
      // 纯新增列；旧行留空即「不是从旧编码映射来的」，不影响七类统计。
      await addMedicationChangeLegacyCodeColumn(db);
    }
    if (from < 28) {
      // V13-33：营养记录补 height_cm（BMI 由身高体重派生，身高必须可回溯；
      // 纯新增列，旧行留空即「当时未量身高」，BMI 仍按已落库的 bmi 列展示）。
      await addNutritionHeightColumn(db);
    }
    if (from < 29) {
      // V13-37：待办中心表（规则命中 → 待办项，完成留痕，按事件去重）。
      await ensureTodoTable(db);
    }
    if (from < 30) {
      // R14-02：疾病事件表（确诊/复发/并发症），纯新增表；
      // 首次打开后由 TimelineEventRepository.syncIncremental() 增量补齐事件。
      await ensureDiseaseEventTable(db);
    }
    if (from < 31) {
      // R14-07：不良反应推送状态列（server_id / synced_at）。
      // 没有这两列时，重复点「同步到服务端」会在服务端建出多条相同事件。
      await addAdverseSyncColumns(db);
    }
    if (from < 32) {
      // R14-11：发作预警评估记录表（每次评估留时间/级别/触发项，供历史与摘要复制）。
      await ensureFlareAssessmentTable(db);
    }
    if (from < 33) {
      // M-27.1（A2）：食谱字典库 9 张内容表 + 索引。
      // 内容是随 App 内置的字典（离线只读），不产生用户数据，因此不进备份/导出；
      // 迁移只做 CREATE ... IF NOT EXISTS，重复执行不报错、不丢数据（幂等）。
      await ensureRecipeContentTables(db);
    }
  }

  /// R14-11：`flare_assessments` 表（onCreate / v32 迁移共用，幂等）。
  ///
  /// 每次发作预警评估写一条：评估时间、级别、标题、触发项（JSON 数组）、
  /// 提示语；不写诊断结论，也不改任何原始记录。
  Future<void> ensureFlareAssessmentTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS flare_assessments (
        id TEXT PRIMARY KEY,
        assessed_at TEXT NOT NULL,
        level TEXT NOT NULL,
        headline TEXT,
        reasons TEXT,
        advice TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_flare_assessments_at ON flare_assessments (assessed_at DESC)',
    );
  }

  /// M-27.1（任务 A2）：食谱字典库的 9 张**内容表**（onCreate / v33 迁移共用，幂等）。
  ///
  /// 内容是随 App 内置的离线字典（`assets/recipe/`），**不产生任何用户数据**：
  /// 不建用户表，不做收藏 / 最近查看 / 筛选历史，也不进备份与导出。
  /// 字段口径见 `docs/recipe-library/M27-数据字典-v3.0.csv` 与需求 4.2；
  /// 索引见需求 4.4（535 条规模，筛选用 SQL 直接聚合，不建 facets 预计算表）。
  ///
  /// 幂等：全部 `CREATE ... IF NOT EXISTS`，重复执行不报错、不清空、不丢数据。
  /// 可回滚：本迁移只新增表与索引，不改任何既有表；回滚只需删掉这 9 张表。
  Future<void> ensureRecipeContentTables(DatabaseExecutor db) async {
    // 4.2.1 内容包：一行 = 一次成功导入的内容包版本（历史版本保留，is_active 标记当前）。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_bundle (
        version TEXT PRIMARY KEY,
        checksum TEXT NOT NULL,
        checksum_algorithm TEXT NOT NULL DEFAULT 'sha256',
        recipe_count INTEGER NOT NULL,
        label_count INTEGER NOT NULL DEFAULT 0,
        label_category_count INTEGER NOT NULL DEFAULT 0,
        nutrient_count INTEGER NOT NULL DEFAULT 0,
        min_app_version TEXT,
        published_at TEXT NOT NULL DEFAULT '',
        content_mode TEXT NOT NULL DEFAULT 'full',
        source_name TEXT,
        source_url TEXT,
        provider TEXT,
        translation_note TEXT,
        loaded_at TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 4.2.2 食谱：source_url / image_url 外链可空（source_name 有 8 道为空需降级）；
    // conflict_flags 是标签与配料的冲突角标数组，按 JSON 文本存（M-27.11）；
    // content_version 记录本行来自哪个内容包版本，便于增量更新定位。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recipe (
        id TEXT PRIMARY KEY,
        name_zh TEXT NOT NULL,
        name_en TEXT NOT NULL,
        slug TEXT NOT NULL,
        source_url TEXT,
        servings REAL NOT NULL,
        total_minutes INTEGER,
        image_url TEXT,
        image_local TEXT,
        source_name TEXT,
        provider TEXT,
        notes_html TEXT,
        notes_zh TEXT,
        label_count INTEGER NOT NULL DEFAULT 0,
        conflict_flags TEXT NOT NULL DEFAULT '[]',
        content_version TEXT NOT NULL
      )
    ''');

    // 4.2.3 标签：6 类分类字典 + 53 项标签。
    // label.category_id 是**逻辑外键**（内容包已校验分类存在）：不建物理外键，
    // 以便 5.2「忽略未知分类」的兜底在库层也成立，不会让整包导入失败。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS label_category (
        category_id TEXT PRIMARY KEY,
        category_zh TEXT NOT NULL,
        category_en TEXT NOT NULL,
        sort_order INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS label (
        tag_id TEXT PRIMARY KEY,
        category_id TEXT NOT NULL,
        label_zh TEXT NOT NULL,
        label_en TEXT NOT NULL,
        explainer_zh TEXT,
        polarity TEXT NOT NULL,
        recipe_count INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        in_source_filter INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 4.2.4 食谱与标签多对多（复合主键）。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recipe_label (
        recipe_id TEXT NOT NULL REFERENCES recipe(id) ON DELETE CASCADE,
        tag_id TEXT NOT NULL REFERENCES label(tag_id) ON DELETE CASCADE,
        PRIMARY KEY (recipe_id, tag_id)
      )
    ''');

    // 4.2.5 配料 / 步骤 / 营养。seq 从 1 起（与「第几步」的展示口径一致）；
    // 配料原文照录（源字段 text / text_zh），不做实体归一；未计量保持 NULL 不写 0。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ingredient (
        recipe_id TEXT NOT NULL REFERENCES recipe(id) ON DELETE CASCADE,
        seq INTEGER NOT NULL,
        raw_en TEXT NOT NULL,
        raw_zh TEXT NOT NULL,
        quantity REAL,
        unit_raw TEXT,
        grams REAL,
        PRIMARY KEY (recipe_id, seq)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS step (
        recipe_id TEXT NOT NULL REFERENCES recipe(id) ON DELETE CASCADE,
        seq INTEGER NOT NULL,
        text_zh TEXT NOT NULL,
        text_en TEXT NOT NULL,
        PRIMARY KEY (recipe_id, seq)
      )
    ''');
    // 营养：每份一个键一行；label_zh 由内容包 nutrients_zh.json 提供（源数据只有英文 key）。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrient (
        recipe_id TEXT NOT NULL REFERENCES recipe(id) ON DELETE CASCADE,
        nutrient_key TEXT NOT NULL,
        label_zh TEXT NOT NULL,
        value REAL NOT NULL,
        unit TEXT NOT NULL,
        per TEXT NOT NULL DEFAULT '每份',
        PRIMARY KEY (recipe_id, nutrient_key)
      )
    ''');

    // 27 项营养的中文名 / 单位 / 覆盖率 / 是否默认展示（顺序按内容包给定的顺序）。
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrients_zh (
        nutrient_key TEXT PRIMARY KEY,
        label_zh TEXT NOT NULL,
        unit TEXT,
        coverage REAL,
        recipe_count INTEGER,
        is_default INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ---- 索引（需求 4.4）
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_name_zh ON recipe (name_zh)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_name_en ON recipe (name_en)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_label_count ON recipe (label_count)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_total_minutes ON recipe (total_minutes)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ingredient_raw_zh ON ingredient (raw_zh)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ingredient_raw_en ON ingredient (raw_en)',
    );
    // 标签筛选（复合索引前导列 tag_id）与详情页取标签各一条。
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_label_tag ON recipe_label (tag_id, recipe_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_recipe_label_recipe ON recipe_label (recipe_id)',
    );
    // 筛选面板按分类取标签（需求 5.2：类内按 sort_order）。
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_label_category_sort ON label_category (sort_order)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_label_sort ON label (category_id, sort_order)',
    );
  }

  /// R14-02：`disease_events` 表（onCreate / v30 迁移共用，幂等）。
  ///
  /// 只记「确诊 / 复发 / 并发症」三值与自述描述，不做分级与建议；
  /// 描述可空，空值落 NULL 而不是空串。
  Future<void> ensureDiseaseEventTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS disease_events (
        id TEXT PRIMARY KEY,
        event_date TEXT NOT NULL,
        event_type TEXT NOT NULL DEFAULT 'diagnosis',
        description TEXT,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_disease_events_date ON disease_events (event_date DESC)',
    );
  }

  /// R14-07：`adverse_events.server_id` / `synced_at` 两列（onCreate / v31 迁移共用，幂等）。
  ///
  /// 本机不良反应事件原先没有推送状态，重复点「同步到服务端」会在服务端建出
  /// 多条相同事件；补两列后只推未推送的行，推成功的回写服务端 id。
  Future<void> addAdverseSyncColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(adverse_events)');
    final existing = <String>{};
    for (final row in info) {
      existing.add('${row['name']}');
    }
    if (!existing.contains('server_id')) {
      await db.execute('ALTER TABLE adverse_events ADD COLUMN server_id TEXT');
    }
    if (!existing.contains('synced_at')) {
      await db.execute('ALTER TABLE adverse_events ADD COLUMN synced_at TEXT');
    }
  }

  /// V13-37：`todos` 表（onCreate / v29 迁移共用，幂等）。
  ///
  /// 去重键 = 规则编码 + 事件身份（日期 / 医嘱行 / 监测项），
  /// 唯一索引保证同一事件重复触发不会生成第二条待办。
  Future<void> ensureTodoTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS todos (
        id TEXT PRIMARY KEY,
        rule_code TEXT NOT NULL,
        dedupe_key TEXT NOT NULL,
        title TEXT NOT NULL,
        detail TEXT,
        evidence TEXT,
        level TEXT NOT NULL DEFAULT 'info',
        status TEXT NOT NULL DEFAULT 'pending',
        note TEXT,
        created_at TEXT NOT NULL,
        completed_at TEXT
      )
    ''');
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_todos_dedupe ON todos(dedupe_key)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_todos_status ON todos(status)',
    );
  }

  /// V13-33：`nutrition_records.height_cm` 列（onCreate / v28 迁移共用）。
  ///
  /// BMI 是派生值，不能只手改结果；身高必须留档，否则事后无法核对 BMI 是否算错。
  Future<void> addNutritionHeightColumn(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(nutrition_records)');
    final existing = <String>{};
    for (final row in info) {
      existing.add('${row['name']}');
    }
    if (existing.contains('height_cm')) return;
    await db.execute('ALTER TABLE nutrition_records ADD COLUMN height_cm REAL');
  }

  /// V13-24：`labs.date_source` 列（onCreate / v25 迁移共用）。
  ///
  /// 取值见 `LabDateSource`：sample / collected / reported / filename / manual。
  /// 空串表示「来源未记录」（旧数据），展示时按「未记录」处理，不当成手工录入。
  Future<void> addLabDateSourceColumn(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(labs)');
    final existing = <String>{};
    for (final row in info) {
      existing.add('${row['name']}');
    }
    if (existing.contains('date_source')) return;
    await db.execute(
        "ALTER TABLE labs ADD COLUMN date_source TEXT NOT NULL DEFAULT ''");
  }

  /// V13-23：统一时间轴事件表（onCreate / v24 迁移共用）。
  ///
  /// - 九类事件共用一张表，`sort_weight` 落同日排序权重（PRD §2.4.1）；
  /// - `(type, ref_id)` 唯一索引保证「同一事件不重复」（增量追加靠它幂等）；
  /// - `at` 存 `YYYY-MM-DD`，查询层用字符串比较即可切 12 个月窗口。
  Future<void> ensureTimelineEventTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS timeline_events (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        at TEXT NOT NULL,
        ref_id TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        subtitle TEXT NOT NULL DEFAULT '',
        payload TEXT NOT NULL DEFAULT '{}',
        sort_weight INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_timeline_unique '
      'ON timeline_events (type, ref_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_timeline_at '
      'ON timeline_events (at DESC, sort_weight DESC)',
    );
  }

  /// V13-22：用药变更史 + 用药监测清单建表（onCreate / v23 迁移共用）。
  ///
  /// - `medication_changes`：PRD §2.2.5 七类变更事件，与「每一次给药」的注射记录分开；
  /// - `monitoring_items`：PRD §2.2.4 监测清单，`planned_frequency` 只接受六值枚举。
  ///
  /// 纯新增表 + 幂等（IF NOT EXISTS），不触碰既有 `medications` 表与数据：
  /// 变更史是「方案变化」，当前用药仍只保留最新方案。
  Future<void> ensureMedicationHistoryTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS medication_changes (
        id TEXT PRIMARY KEY,
        change_date TEXT NOT NULL,
        drug TEXT NOT NULL,
        change_type TEXT NOT NULL,
        before_text TEXT,
        after_text TEXT,
        reason TEXT,
        source TEXT,
        medication_id TEXT,
        note TEXT,
        legacy_code TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_medication_changes_date
      ON medication_changes (change_date DESC)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS monitoring_items (
        id TEXT PRIMARY KEY,
        drug TEXT NOT NULL,
        item TEXT NOT NULL,
        planned_frequency TEXT NOT NULL DEFAULT 'as_directed',
        last_date TEXT,
        last_result TEXT,
        reviewed INTEGER NOT NULL DEFAULT 0,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_monitoring_items_drug
      ON monitoring_items (drug, item)
    ''');
  }

  /// V13-12：检查评分三拆列（onCreate / v15 迁移共用）。
  ///
  /// 幂等：逐列判存后 ALTER。历史行按「原文原样保留 + 类型关键词推断」回填，
  /// 推断只读旧 `score` 文本，不改写旧值。
  Future<void> addExamScoreColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(exams)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    Future<void> add(String name, String ddl) async {
      if (existing.contains(name)) return;
      await db.execute('ALTER TABLE exams ADD COLUMN $name $ddl');
      existing.add(name);
    }

    await add('score_type', "TEXT NOT NULL DEFAULT ''");
    await add('score_value', 'REAL');
    await add('score_raw', 'TEXT');
    await add('score_table_version', 'TEXT');

    // 回填：score_raw 取旧 score 原文；类型按关键词推断（SES-CD / IBUS-SAS / Limberg）。
    await db.execute('''
      UPDATE exams SET
        score_raw = score,
        score_type = CASE
          WHEN score LIKE '%SES%CD%' THEN 'SES-CD'
          WHEN score LIKE '%IBUS%SAS%' THEN 'IBUS-SAS'
          WHEN score LIKE '%Limberg%' THEN 'Limberg'
          WHEN score IS NOT NULL AND TRIM(score) <> '' THEN 'OTHER'
          ELSE ''
        END
      WHERE score_raw IS NULL
    ''');

    // 数值回填：仅当原文整体是一个数字时才落 score_value，避免把 '12 分' 之类猜成数值。
    await db.execute('''
      UPDATE exams SET score_value = CAST(TRIM(score) AS REAL)
      WHERE score_value IS NULL
        AND score IS NOT NULL
        AND TRIM(score) GLOB '[0-9]*'
        -- 只回填「整体就是一个数字」的原文，`12 分` / `SES-CD 12` 不猜。
       AND TRIM(score) NOT GLOB '*[^0-9.]*'
   ''');
  }

  /// V13-14：检查类型六值编码列（onCreate / v16 迁移共用）。
  ///
  /// 幂等：先判列存在再 ALTER。回填只写 `type_code`，`type` 原值一字不动，
  /// 因此「原报告名称可查」永远成立；空值或无法识别的类型归 other，
  /// 统计分组不会出现「未知」。
  Future<void> addExamTypeCodeColumn(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(exams)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    if (!existing.contains('type_code')) {
      await db.execute(
        "ALTER TABLE exams ADD COLUMN type_code TEXT NOT NULL DEFAULT ''",
      );
    }
    // 回填：以 type 原文为准重新计算，已存在且一致的代码跳过写库。
    final rows = await db.query('exams', columns: ['id', 'type', 'type_code']);
    for (final row in rows) {
      final code = examTypeCodeFromText(row['type'] as String?);
      if ((row['type_code'] as String? ?? '') == code) continue;
      await db.update(
        'exams',
        {'type_code': code},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  /// V13-20：注射记录补下次预约 / 排期规则 / 偏差字段（幂等）。
  ///
  /// 只加列不改旧数据：旧行 `schedule_rule` 为空串即「未设预约」，
  /// 读取侧 `resolveNextInjection` 回退到最早未完成计划日期，不报错。
  Future<void> addInjectionScheduleColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(injections)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    Future<void> add(String name, String ddl) async {
      if (existing.contains(name)) return;
      await db.execute('ALTER TABLE injections ADD COLUMN $name $ddl');
      existing.add(name);
    }

    await add('next_appointment', 'TEXT');
    await add('schedule_rule', 'TEXT NOT NULL DEFAULT \'\'');
    await add('deviation_days', 'INTEGER');
    await add('deviation_reason', 'TEXT');
    await add('deviation_note', 'TEXT');
    await add('reschedule_log', 'TEXT');
  }

  /// V13-19：每日症状日记新增体重 / 体温 / 急性加重 / 夜间症状（幂等）。
  ///
  /// 幂等：逐列判存后 ALTER；重复调用 0 变更。历史日记新列留 NULL，
  /// 不填默认值——「没量过」与「量了但正常」必须能区分。
  Future<void> addSymptomWellnessColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(symptom_diaries)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    Future<void> add(String name, String ddl) async {
      if (existing.contains(name)) return;
      await db.execute('ALTER TABLE symptom_diaries ADD COLUMN $name $ddl');
      existing.add(name);
    }

    await add('weight_kg', 'REAL');
    await add('fever_c', 'REAL');
    await add('flare_flag', 'INTEGER');
    await add('nocturnal_symptom', 'INTEGER');
  }

  /// V13-21：记录型实体建表（onCreate / v22 迁移共用）。
  ///
  /// 4 张表覆盖 PRD §3.1 的 5 个实体：
  /// Encounter → `encounters`；VaccinationRecord / InfectionScreening →
  /// `immunizations`（category 区分，与 §3.1 字段表一致）；
  /// NutritionRecord → `nutrition_records`；PsychCheck → `psych_checks`。
  /// 纯新增表，幂等；不动任何既有表与数据。
  Future<void> ensureRecordTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS encounters (
        id TEXT PRIMARY KEY,
        visit_date TEXT NOT NULL,
        encounter_type TEXT NOT NULL DEFAULT 'outpatient',
        facility TEXT,
        department TEXT,
        doctor TEXT,
        chief_complaint TEXT,
        management TEXT,
        admitted_at TEXT,
        discharged_at TEXT,
        admission_no TEXT,
        discharge_summary_path TEXT,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_encounters_date ON encounters (visit_date DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS immunizations (
        id TEXT PRIMARY KEY,
        record_date TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'vaccine',
        item TEXT NOT NULL DEFAULT '',
        dose_no INTEGER,
        result TEXT,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_immunizations_date ON immunizations (record_date DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrition_records (
        id TEXT PRIMARY KEY,
        record_date TEXT NOT NULL,
        weight_kg REAL,
        height_cm REAL,
        bmi REAL,
        special_diet TEXT,
        diet_start TEXT,
        diet_end TEXT,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_nutrition_date ON nutrition_records (record_date DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS psych_checks (
        id TEXT PRIMARY KEY,
        check_date TEXT NOT NULL,
        phq2 INTEGER,
        gad2 INTEGER,
        work_affected_days INTEGER,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_psych_date ON psych_checks (check_date DESC)',
    );
  }

  /// V13-18：检查记录服务端化列（onCreate / v19 迁移共用）。
  ///
  /// 幂等：逐列判存后 ALTER。历史行 report_path/server_id/synced_at 留空，
  /// 不臆造索引，也不因此阻塞任何既有数据读取。
  Future<void> addExamSyncColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(exams)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    Future<void> add(String name, String ddl) async {
      if (existing.contains(name)) return;
      await db.execute('ALTER TABLE exams ADD COLUMN $name $ddl');
      existing.add(name);
    }

    await add('report_path', 'TEXT');
    await add('server_id', 'TEXT');
    await add('synced_at', 'TEXT');
  }

  /// V13-27：`exams.note` 列（onCreate / v26 迁移共用）。
  ///
  /// 用途只有一个：同一份报告单含多个检查项目、共用同一段所见时，
  /// 合并成 1 条记录并把全部项目名写在这里（PRD §2.1.4）。
  /// 幂等：列已存在直接返回，历史行留空即「无备注」。
  Future<void> addExamNoteColumn(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(exams)');
    for (final row in info) {
      if (row['name'].toString() == 'note') return;
    }
    await db.execute('ALTER TABLE exams ADD COLUMN note TEXT');
  }

  /// V13-30：`medication_changes.legacy_code` 列（onCreate / v27 迁移共用）。
  ///
  /// 服务端旧编码（adjust/pause/resume/stop/switch）映射到七类后，
  /// 原值留在这里可追溯；新编码写入 NULL。
  /// 幂等：列已存在直接返回。
  Future<void> addMedicationChangeLegacyCodeColumn(
    DatabaseExecutor db,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info(medication_changes)');
    for (final row in info) {
      if (row['name'].toString() == 'legacy_code') return;
    }
    await db.execute(
      'ALTER TABLE medication_changes ADD COLUMN legacy_code TEXT',
    );
  }

  /// V13-11：解析追溯列与准确率统计表（onCreate / v14 迁移共用）。
  ///
  /// 幂等：逐列检查后 ALTER，统计表用 IF NOT EXISTS。
  Future<void> addLabTraceColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(lab_items)');
    final existing = <String>{};
    for (final row in info) {
      existing.add(row['name'].toString());
    }
    Future<void> add(String name, String ddl) async {
      if (existing.contains(name)) return;
      await db.execute('ALTER TABLE lab_items ADD COLUMN $name $ddl');
      existing.add(name);
    }

    await add('confidence', 'REAL');
    await add('aliases_hit', 'TEXT');
    await add('source_pdf', 'TEXT');
    await add('corrected', 'INTEGER NOT NULL DEFAULT 0');
    await _createParseSkillStatsTable(db);
  }

  /// 解析准确率聚合表：按 医院 × 报告类型 × 引擎 累计样本。
  ///
  /// 口径（PRD §2.1.1）：准确率 = 未被人工改动的解析项 / 解析项总数；
  /// 只有解析来源（skill/ai）且用户确认保存的记录才计入。
  Future<void> _createParseSkillStatsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS parse_skill_stats (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        hospital TEXT NOT NULL,
        report_type TEXT NOT NULL,
        engine TEXT NOT NULL DEFAULT 'unknown',
        total_items INTEGER NOT NULL DEFAULT 0,
        untouched_items INTEGER NOT NULL DEFAULT 0,
        last_at TEXT NOT NULL,
        UNIQUE(hospital, report_type, engine)
      )
    ''');
  }

  /// V13-15：解析待核对队列表（onCreate / v17 迁移共用）。
  ///
  /// 幂等：`CREATE TABLE IF NOT EXISTS` + 唯一索引。`file_name` 唯一，
  /// 同一文件重复解析失败只累加 `fail_count`，不新增行（PRD §2.1.6.1）。
  ///
  /// 公开是为了迁移测试能直接调用（旧库只缺这一张表）。
  Future<void> ensureParseReviewQueueTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS parse_review_queue (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        pdf_path TEXT,
        -- 已识别 / 缺失字段，JSON 数组字符串（便于人工补录时对照）
        recognized_fields TEXT,
        missing_fields TEXT,
        reason TEXT,
        added_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        fail_count INTEGER NOT NULL DEFAULT 1,
        note TEXT
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_parse_review_file
      ON parse_review_queue (file_name)
    ''');
  }

  /// V13-16：已处理 PDF 清单（onCreate / v18 迁移共用）。
  ///
  /// 幂等：`CREATE TABLE IF NOT EXISTS` + 去重键唯一索引。
  /// `dedupe_key` 唯一是「同日期同项目不新增行」的数据库级兜底；
  /// 同名文件靠 `file_name + file_size` 比对判定是否 `skipped_duplicate`。
  /// 公开是为了迁移测试能直接调用（旧库只缺这一张表）。
  Future<void> ensureProcessedPdfLogTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS processed_pdf_log (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        file_size INTEGER,
        report_date TEXT NOT NULL DEFAULT '',
        kind TEXT NOT NULL DEFAULT 'lab',
        dedupe_key TEXT NOT NULL,
        processed_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'done',
        result_json TEXT,
        note TEXT
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_processed_pdf_dedupe
      ON processed_pdf_log (dedupe_key)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_processed_pdf_at
      ON processed_pdf_log (processed_at DESC)
    ''');
  }

  /// 宽表与列登记表（onCreate / v11 迁移共用）。
  Future<void> _createLabWideTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lab_wide (
        lab_id TEXT PRIMARY KEY REFERENCES labs(id) ON DELETE CASCADE,
        date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        unit_overrides_json TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lab_metric_columns (
        metric_code TEXT PRIMARY KEY,
        column_name TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        unit TEXT,
        tier TEXT NOT NULL,
        first_seen_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_lab_wide_date ON lab_wide (date)',
    );
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String typeSql,
  ) async {
    try {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $typeSql');
    } catch (_) {
      // 列已存在（迁移重入 / 明文库已含新列）
    }
  }

  /// 校验加密库可被当前密钥打开（健康检查用）。
  Future<bool> verifyOpenable() async {
    try {
      final db = await database;
      await db.rawQuery('SELECT count(*) FROM sqlite_master');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
    _opening = null;
  }

  /// 诊断用：库文件大小与是否加密（cipher_provider 非空）。
  Future<Map<String, Object?>> probe() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, dbFileName);
    final size = await File(path).length().catchError((_) => 0);
    final db = await database;
    final rows = await db.rawQuery('PRAGMA cipher_provider');
    return {
      'path': path,
      'sizeBytes': size,
      'cipherProvider': rows.isEmpty ? null : rows.first.values.first,
      'hasKey': await DbKeyService.instance.hasKey(),
    };
  }
}

/// V13-09 迁移：为 lab_items 增加参考范围来源列（ref_source / ref_text）。
///
/// 抽成顶层函数以便测试直接对 v11 形态的库调用（幂等，可重入）。
/// 历史行不猜来源：默认 'mapping'，UI 标注「来自映射表」。
Future<void> addLabItemRefSourceColumns(DatabaseExecutor db) async {
  Future<void> addColumn(String column, String typeSql) async {
    try {
      await db.execute('ALTER TABLE lab_items ADD COLUMN $column $typeSql');
    } catch (_) {
      // 列已存在（迁移重入 / 库已含新列）
    }
  }

  await addColumn('ref_source', "TEXT NOT NULL DEFAULT 'mapping'");
  await addColumn('ref_text', 'TEXT');
}

/// V13-10 迁移：重建 `lab_items`，让 `value` 可空并增加值语义三列。
///
/// 为什么重建表：SQLite 无法用 ALTER TABLE 去掉 NOT NULL 约束，只能
/// 「建新表 → 复制 → 换名」。`lab_items` 是叶子表（无子表、无索引、
/// 无触发器），换名不会破坏其他表的外键。
///
/// 数据口径：
/// - 旧行的数值原样复制（不重算、不改写）；
/// - `value_text` 按旧数值回填为等价格式（`2.0` → `2`），保证 UI 展示一致；
/// - `value_operator` 置空、`value_qualitative` 置 0：旧数据无法证明存在
///   运算符或定性原文，不猜测。
///
/// 幂等：表已含 `value_text` 列时直接返回，可安全重入（onCreate 后
/// `_onUpgrade(1, v)` 也会走到这里）。
Future<void> rebuildLabItemsWithValueSemantics(DatabaseExecutor db) async {
  final info = await db.rawQuery('PRAGMA table_info(lab_items)');
  final columns = {for (final r in info) 'undefined': r};
  if (columns.containsKey('value_text')) return;

  final refSourceExpr =
      columns.containsKey('ref_source') ? 'ref_source' : "'mapping'";
  final refTextExpr = columns.containsKey('ref_text') ? 'ref_text' : 'NULL';

  await db.execute('''
    CREATE TABLE IF NOT EXISTS lab_items_v13 (
      id TEXT PRIMARY KEY,
      lab_id TEXT NOT NULL REFERENCES labs(id) ON DELETE CASCADE,
      name_norm TEXT NOT NULL,
      name_raw TEXT NOT NULL,
      value REAL,
      unit TEXT,
      ref_min REAL,
      ref_max REAL,
      flag TEXT,
      ref_source TEXT NOT NULL DEFAULT 'mapping',
      ref_text TEXT,
      value_text TEXT,
      value_operator TEXT NOT NULL DEFAULT '',
      value_qualitative INTEGER NOT NULL DEFAULT 0
    )
  ''');

  // 数值 → 原文：整数不带 .0，与 UI 展示口径一致。
  await db.execute('''
    INSERT INTO lab_items_v13
      (id, lab_id, name_norm, name_raw, value, unit, ref_min, ref_max, flag,
       ref_source, ref_text, value_text, value_operator, value_qualitative)
    SELECT
      id, lab_id, name_norm, name_raw, value, unit, ref_min, ref_max, flag,
      $refSourceExpr, $refTextExpr,
      CASE
        WHEN value IS NULL THEN NULL
        WHEN value = CAST(value AS INTEGER) THEN CAST(CAST(value AS INTEGER) AS TEXT)
        ELSE CAST(value AS TEXT)
      END,
      '',
      0
    FROM lab_items
  ''');

  await db.execute('DROP TABLE lab_items');
  await db.execute('ALTER TABLE lab_items_v13 RENAME TO lab_items');
}
