import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 测试库 schema（与 local_db 的 labs/备份相关表对齐）。
/// 非 `_test.dart` 命名，不会被 flutter test 当作测试用例执行。
Future<Database> openTestDb(String name) async {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  final path = p.join(
    await factory.getDatabasesPath(),
    '$name.db',
  );
  await factory.deleteDatabase(path);
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE labs (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            hospital TEXT,
            source TEXT NOT NULL DEFAULT 'manual',
            -- V13-24：日期来源（样本号/采集日期/报告时间/文件名/手工）
            date_source TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE lab_items (
            id TEXT PRIMARY KEY,
            lab_id TEXT NOT NULL,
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
            value_qualitative INTEGER NOT NULL DEFAULT 0,
            -- V13-11：解析追溯
            confidence REAL,
            aliases_hit TEXT,
            source_pdf TEXT,
            corrected INTEGER NOT NULL DEFAULT 0
          )
        ''');
        // V13-11：解析准确率聚合表（与 LocalDb 同构）。
        await db.execute('''
          CREATE TABLE parse_skill_stats (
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
        // V13-15：解析待核对队列（与 LocalDb 同构）。
        await db.execute('''
          CREATE TABLE parse_review_queue (
            id TEXT PRIMARY KEY,
            file_name TEXT NOT NULL,
            pdf_path TEXT,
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
          CREATE UNIQUE INDEX idx_parse_review_file
          ON parse_review_queue (file_name)
        ''');
        // V13-16：已处理 PDF 清单（与 LocalDb 同构）。
        await db.execute('''
          CREATE TABLE processed_pdf_log (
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
          CREATE UNIQUE INDEX idx_processed_pdf_dedupe
          ON processed_pdf_log (dedupe_key)
        ''');
        await db.execute('''
          CREATE INDEX idx_processed_pdf_at
          ON processed_pdf_log (processed_at DESC)
        ''');
        // V13-22：用药变更史与监测清单（与 LocalDb v23 同构）。
        await db.execute('''
          CREATE TABLE medication_changes (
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
          CREATE TABLE monitoring_items (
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
        // V13-08：宽表与列登记表（LocalDb v11 同构）。
        await db.execute('''
          CREATE TABLE lab_wide (
            lab_id TEXT PRIMARY KEY REFERENCES labs(id) ON DELETE CASCADE,
            date TEXT NOT NULL,
            created_at TEXT NOT NULL,
            unit_overrides_json TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE lab_metric_columns (
            metric_code TEXT PRIMARY KEY,
            column_name TEXT NOT NULL UNIQUE,
            name TEXT NOT NULL,
            unit TEXT,
            tier TEXT NOT NULL,
            first_seen_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE medications (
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
          CREATE TABLE adverse_events (
            id TEXT PRIMARY KEY,
            medication_id TEXT NOT NULL,
            title TEXT NOT NULL,
            severity TEXT NOT NULL DEFAULT 'mild',
            occurred_at TEXT NOT NULL,
            notes TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE injections (
            id TEXT PRIMARY KEY,
            drug TEXT NOT NULL,
            planned_date TEXT NOT NULL,
            actual_date TEXT,
            phase TEXT NOT NULL,
            dose TEXT NOT NULL,
            route TEXT NOT NULL,
            week_number INTEGER NOT NULL,
            notes TEXT,
            next_appointment TEXT,
            schedule_rule TEXT NOT NULL DEFAULT '',
            deviation_days INTEGER,
            deviation_reason TEXT,
            deviation_note TEXT,
            reschedule_log TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE medication_checkins (
            id TEXT PRIMARY KEY,
            medication_id TEXT NOT NULL,
            date TEXT NOT NULL,
            slot TEXT NOT NULL,
            taken_at TEXT,
            created_at TEXT NOT NULL,
            UNIQUE(medication_id, date, slot)
          )
        ''');
        await db.execute('''
          CREATE TABLE symptom_diaries (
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
            urgency INTEGER,
            mucus INTEGER,
            bowel_count INTEGER,
            oral_ulcer INTEGER,
            joint_pain INTEGER,
            joint_pain_site TEXT,
            custom_items TEXT,
            sleep_hours REAL,
            sleep_quality INTEGER,
            sleep_insomnia INTEGER,
            night_wakes INTEGER,
            stress_level INTEGER,
            stress_source TEXT,
            data_flags INTEGER NOT NULL DEFAULT 0,
            -- V13-19：体重 / 体温 / 急性加重 / 夜间症状（与 LocalDb v20 同构）。
            weight_kg REAL,
            fever_c REAL,
            flare_flag INTEGER,
            nocturnal_symptom INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE bathroom_records (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            time TEXT,
            stool_type INTEGER,
            urgency INTEGER,
            blood INTEGER,
            mucus INTEGER,
            notes TEXT,
            source TEXT NOT NULL DEFAULT 'manual',
            daily_count INTEGER,
            diarrhea_count INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE quality_surveys (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            kind TEXT NOT NULL,
            total INTEGER NOT NULL,
            detail_json TEXT,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE exams (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            type TEXT NOT NULL,
            body_part TEXT,
            findings TEXT,
            diagnosis TEXT,
            score TEXT,
            -- V13-12：评分三拆（与 LocalDb v15 同构）。
            score_type TEXT NOT NULL DEFAULT '',
            score_value REAL,
            score_raw TEXT,
            score_table_version TEXT,
            -- V13-18：报告索引 + 服务端同步标记（与 LocalDb v19 同构）。
            report_path TEXT,
            server_id TEXT,
            synced_at TEXT,
            -- V13-14：六值类型编码（与 LocalDb v16 同构）。
            type_code TEXT NOT NULL DEFAULT '',
            comparison TEXT,
            -- V13-27：备注（同一报告单多项目合并时列全部项目名）。
            note TEXT,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE surgeries (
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
        await db.execute('''
          CREATE TABLE food_logs (
            id TEXT PRIMARY KEY,
            date TEXT NOT NULL,
            meal TEXT,
            foods TEXT NOT NULL,
            created_at TEXT,
            calories REAL,
            protein_g REAL
          )
        ''');
        await db.execute('''
          CREATE TABLE drug_reviews (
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
        // V13-21：记录型实体（与 LocalDb v22 同构）。
        await db.execute('''
          CREATE TABLE encounters (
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
        await db.execute('''
          CREATE TABLE immunizations (
            id TEXT PRIMARY KEY,
            record_date TEXT NOT NULL,
            category TEXT NOT NULL DEFAULT 'vaccine',
            item TEXT NOT NULL,
            dose_no TEXT,
            result TEXT,
            note TEXT,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE nutrition_records (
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
        await db.execute('''
          CREATE TABLE psych_checks (
            id TEXT PRIMARY KEY,
            check_date TEXT NOT NULL,
            phq2 INTEGER,
            gad2 INTEGER,
            work_affected_days INTEGER,
            note TEXT,
            created_at TEXT NOT NULL
          )
        ''');
        // V13-23：统一时间轴事件表（与 LocalDb v24 同构）。
        await db.execute('''
          CREATE TABLE timeline_events (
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
        await db.execute('''
          CREATE UNIQUE INDEX idx_timeline_unique
          ON timeline_events (type, ref_id)
        ''');
        await db.execute('''
          CREATE INDEX idx_timeline_at
          ON timeline_events (at DESC, sort_weight DESC)
        ''');
      },
    ),
  );
}
