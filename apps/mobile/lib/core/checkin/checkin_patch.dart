import 'dart:convert';

/// P1-2：打卡 25 个可写字段的**唯一真源**。
///
/// 抽出来的原因：列名原先散落在两处（`SymptomRepository.upsert` 的 map 与
/// 打卡页的控件），补录页因此只能挂 4 个控件；加字段时必须同时改两处，
/// 迟早分叉。这里把「有哪些列」和「草稿长什么样」收在一处。

/// `symptom_diaries` 的 25 个可写字段（snake_case，与表列名逐字一致）。
const List<String> kCheckinColumns = [
  'pain_level',
  'diarrhea_count',
  'stool_type',
  'bloody_stool',
  'bloating',
  'fatigue',
  'nausea',
  'overall_feeling',
  'urgency',
  'mucus',
  'bowel_count',
  'oral_ulcer',
  'joint_pain',
  'joint_pain_site',
  'custom_items',
  'sleep_hours',
  'sleep_quality',
  'sleep_insomnia',
  'night_wakes',
  'stress_level',
  'stress_source',
  'weight_kg',
  'fever_c',
  'flare_flag',
  'nocturnal_symptom',
];

/// 打卡/补录的草稿。
///
/// * 字段名与 `SymptomRepository.upsert` 的参数名逐字一致（camelCase），
///   `toPatch()` 再映射成 snake_case 列名；
/// * 只有进过 [touched] 的字段才会出现在 [toPatch] 里——补录「没碰过的项
///   不算改动」，这是不清空当天已有记录的关键；
/// * [fromRow] 只负责预填，**不标任何 touched**（打开页面不等于改动）。
class CheckinDraft {
  CheckinDraft({
    this.painLevel,
    this.diarrheaCount,
    this.stoolType,
    this.bloodyStool,
    this.bloating,
    this.fatigue,
    this.nausea,
    this.overallFeeling,
    this.urgency,
    this.mucus,
    this.bowelCount,
    this.oralUlcer,
    this.jointPain,
    this.jointPainSite,
    this.customItemsJson,
    this.sleepHours,
    this.sleepQuality,
    this.sleepInsomnia,
    this.nightWakes,
    this.stressLevel,
    this.stressSource,
    this.weightKg,
    this.feverC,
    this.flareFlag,
    this.nocturnalSymptom,
    Set<String>? touched,
  }) : touched = touched ?? <String>{};

  /// 从 `symptom_diaries` 的一行构造（键名 snake_case）。
  /// 只预填，不标记任何改动。
  factory CheckinDraft.fromRow(Map<String, dynamic>? row) {
    final r = row ?? const <String, dynamic>{};
    return CheckinDraft(
      painLevel: _asInt(r['pain_level']),
      diarrheaCount: _asInt(r['diarrhea_count']),
      stoolType: _asInt(r['stool_type']),
      bloodyStool: _asString(r['bloody_stool']),
      bloating: _asInt(r['bloating']),
      fatigue: _asInt(r['fatigue']),
      nausea: _asBool(r['nausea']),
      overallFeeling: _asString(r['overall_feeling']),
      urgency: _asBool(r['urgency']),
      mucus: _asBool(r['mucus']),
      bowelCount: _asInt(r['bowel_count']),
      oralUlcer: _asBool(r['oral_ulcer']),
      jointPain: _asBool(r['joint_pain']),
      jointPainSite: _asString(r['joint_pain_site']),
      customItemsJson: _asString(r['custom_items']),
      sleepHours: _asDouble(r['sleep_hours']),
      sleepQuality: _asInt(r['sleep_quality']),
      sleepInsomnia: _asBool(r['sleep_insomnia']),
      nightWakes: _asInt(r['night_wakes']),
      stressLevel: _asInt(r['stress_level']),
      stressSource: _asString(r['stress_source']),
      weightKg: _asDouble(r['weight_kg']),
      feverC: _asDouble(r['fever_c']),
      flareFlag: _asBool(r['flare_flag']),
      nocturnalSymptom: _asBool(r['nocturnal_symptom']),
    );
  }

  int? painLevel;
  int? diarrheaCount;
  int? stoolType;
  String? bloodyStool;
  int? bloating;
  int? fatigue;
  bool? nausea;
  String? overallFeeling;
  bool? urgency;
  bool? mucus;
  int? bowelCount;
  bool? oralUlcer;
  bool? jointPain;
  String? jointPainSite;
  String? customItemsJson;
  double? sleepHours;
  int? sleepQuality;
  bool? sleepInsomnia;
  int? nightWakes;
  int? stressLevel;
  String? stressSource;
  double? weightKg;
  double? feverC;
  bool? flareFlag;
  bool? nocturnalSymptom;

  /// 被本人改过的列名（snake_case）。
  final Set<String> touched;

  /// 标记某列被改过并写入新值。传 `null` 表示「明确清空这一列」。
  void touch(String column, Object? value) {
    touched.add(column);
    switch (column) {
      case 'pain_level':
        painLevel = _asInt(value);
      case 'diarrhea_count':
        diarrheaCount = _asInt(value);
      case 'stool_type':
        stoolType = _asInt(value);
      case 'bloody_stool':
        bloodyStool = _asString(value);
      case 'bloating':
        bloating = _asInt(value);
      case 'fatigue':
        fatigue = _asInt(value);
      case 'nausea':
        nausea = _asBool(value);
      case 'overall_feeling':
        overallFeeling = _asString(value);
      case 'urgency':
        urgency = _asBool(value);
      case 'mucus':
        mucus = _asBool(value);
      case 'bowel_count':
        bowelCount = _asInt(value);
      case 'oral_ulcer':
        oralUlcer = _asBool(value);
      case 'joint_pain':
        jointPain = _asBool(value);
      case 'joint_pain_site':
        jointPainSite = _asString(value);
      case 'custom_items':
        customItemsJson = _asString(value);
      case 'sleep_hours':
        sleepHours = _asDouble(value);
      case 'sleep_quality':
        sleepQuality = _asInt(value);
      case 'sleep_insomnia':
        sleepInsomnia = _asBool(value);
      case 'night_wakes':
        nightWakes = _asInt(value);
      case 'stress_level':
        stressLevel = _asInt(value);
      case 'stress_source':
        stressSource = _asString(value);
      case 'weight_kg':
        weightKg = _asDouble(value);
      case 'fever_c':
        feverC = _asDouble(value);
      case 'flare_flag':
        flareFlag = _asBool(value);
      case 'nocturnal_symptom':
        nocturnalSymptom = _asBool(value);
    }
  }

  /// 只输出 touched 的列，布尔列按 `upsert` 的口径转 1/0。
  Map<String, Object?> toPatch() => _rowValues(touched.contains);

  /// U12：整行 upsert 的 25 列取值——输出 [kCheckinColumns] 的全部列，
  /// 未提供的字段同样落键（值为 null）。与 [toPatch] 共用同一份列名/类型映射，
  /// `SymptomRepository.upsert` 不再手写第二份 map；`id`/`date`/`data_flags`
  /// 不属于可写列，由仓库自行维护。
  Map<String, Object?> toFullRow() => _rowValues((_) => true);

  Map<String, Object?> _rowValues(bool Function(String column) include) {
    final row = <String, Object?>{};
    void put(String column, Object? value) {
      if (include(column)) row[column] = value;
    }

    put('pain_level', painLevel);
    put('diarrhea_count', diarrheaCount);
    put('stool_type', stoolType);
    put('bloody_stool', bloodyStool);
    put('bloating', bloating);
    put('fatigue', fatigue);
    put('nausea', nausea == null ? null : (nausea! ? 1 : 0));
    put('overall_feeling', overallFeeling);
    put('urgency', urgency == null ? null : (urgency! ? 1 : 0));
    put('mucus', mucus == null ? null : (mucus! ? 1 : 0));
    put('bowel_count', bowelCount);
    put('oral_ulcer', oralUlcer == null ? null : (oralUlcer! ? 1 : 0));
    put('joint_pain', jointPain == null ? null : (jointPain! ? 1 : 0));
    put('joint_pain_site', jointPainSite);
    put('custom_items', customItemsJson);
    put('sleep_hours', sleepHours);
    put('sleep_quality', sleepQuality);
    put('sleep_insomnia',
        sleepInsomnia == null ? null : (sleepInsomnia! ? 1 : 0));
    put('night_wakes', nightWakes);
    put('stress_level', stressLevel);
    put('stress_source', stressSource);
    put('weight_kg', weightKg);
    put('fever_c', feverC);
    put('flare_flag', flareFlag == null ? null : (flareFlag! ? 1 : 0));
    put('nocturnal_symptom',
        nocturnalSymptom == null ? null : (nocturnalSymptom! ? 1 : 0));
    // 不变式：输出行的键必须是 kCheckinColumns 的子集。
    // 将来加字段却忘了同步 kCheckinColumns，debug 构建会立刻炸在这里，
    // 而不是等到 SQL 报「no column named xxx」。
    assert(row.keys.every(kCheckinColumns.contains));
    return row;
  }

  /// `custom_items` 是否是合法 JSON 数组（空串视为未填）。
  bool get customItemsValid {
    final t = customItemsJson?.trim() ?? '';
    if (t.isEmpty) return true;
    try {
      return jsonDecode(t) is List;
    } catch (_) {
      return false;
    }
  }
}

int? _asInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.round();
  return int.tryParse('$v'.trim());
}

double? _asDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.trim());
}

String? _asString(Object? v) {
  if (v == null) return null;
  final t = '$v'.trim();
  return t.isEmpty ? null : t;
}

bool? _asBool(Object? v) {
  if (v == null) return null;
  if (v is bool) return v;
  if (v is num) return v != 0;
  final t = '$v'.trim().toLowerCase();
  if (t.isEmpty) return null;
  return t == '1' || t == 'true' || t == 'yes';
}
