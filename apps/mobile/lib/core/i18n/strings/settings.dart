// P1-6：设置页文案（中英各一份，key 与壳层用同一套 `t()` 查表）。

// 拆文件理由见 `docs/IBDers-remediation/B8.md` §P1-6：
/// `app_locale.dart` 只留壳层，设置页按域独立成文件，
/// 后续业务页按域追加，避免单文件膨胀到 2000 行。
///
/// 约定：
/// - key 一律 `settings.` 前缀；
/// - 需要插值的文案用 `{name}` 占位，调用侧 `replaceAll('{name}', value)`；
/// - 不引入 arb、不加依赖（裁定 6）。
class SettingsStrings {
  const SettingsStrings._();

  static const Map<String, Map<String, String>> map = <String, Map<String, String>>{
    'zh': <String, String>{
      // 注射提醒
      'settings.injectionLeadTitle': '注射提醒提前量',
      'settings.leadSameDay': '当天',
      'settings.leadDaysBefore': '提前 {n} 天',
      'settings.msgInjectionRescheduled': '注射提醒已按「{a}」重排',
      'settings.injectionGroup': '注射提醒（本地）',
      'settings.injectionGroupDesc': '本地通知（{a}）；关网可用，不依赖推送',
      // 用药提醒
      'settings.medicationTime': '用药提醒时刻',
      'settings.medicationGroup': '用药提醒（按给药频次）',
      'settings.medicationGroupDesc':
          '每日 / 隔日 / 每周一次按频次提醒，按需不提醒；频次未标注时按每日 {h}:00 兜底；通知不含药名/剂量',
      'settings.msgMedicationOn': '用药提醒已开启（按给药频次；未标注频次的药物按每日 {h}:00）',
      'settings.msgMedicationOff': '用药提醒已关闭',
      'settings.msgMedicationTimeChanged': '用药提醒时刻已改为 {t}:00',
      // 复查提醒
      'settings.followupGroup': '复查提醒（自定义）',
      'settings.followupGroupDesc': '维护复查项目与日期；首页显示最近一条的倒计时',
      'settings.followupEmpty': '暂无复查提醒；复查项目与频率请遵医嘱',
      'settings.msgFollowupAdded': '已添加复查提醒（{d} 09:00）；复查项目请遵医嘱',
      // 解析工具
      'settings.aiParseGroup': 'AI 解析（可选）',
      'settings.aiParseDesc': '未配置 LLM_API_KEY 时走 Skill；否则 Skill 未命中走 LLM',
      'settings.clearCacheTooltip': '清理本地 Skill 缓存',
      'settings.clearCacheTitle': '清理本地 Skill 缓存？',
      'settings.clearCacheBody':
          '将删除本机保存的解析模板缓存（不含检验数据）。\n下次解析会走云端，确认后可重新生成。',
      'settings.clearAction': '清理',
      'settings.msgCacheCleared': '本地 Skill 缓存已清理',
      'settings.parseQueueTitle': '解析待核对队列',
      'settings.parseQueueDesc': '待核对 {n} 条 · 解析失败或未解析出指标的报告',
      'settings.processedPdfTitle': '已处理 PDF 清单',
      'settings.processedPdfDesc':
          '已记录 {n} 份报告 · 用完即删只删原件，不删处理痕迹',
      'settings.dataCheckupTitle': '数据体检',
      'settings.dataCheckupDesc':
          '11 项完整性自检：表结构/待核对/注射与监测逾期/未来日期/参考范围来源 …',
      // 本机身份与备份
      'settings.localIdentity': '本机身份',
      'settings.backupOn': '密文备份已开启',
      'settings.backupLocalOnly': '仅本机 · 未备份',
      'settings.setPassphrase': '设置备份口令',
      'settings.passphraseHint': '口令（仅本机保存，用于加密云备份）',
      'settings.ok': '确定',
      'settings.msgBackupEnabled': '已开启密文备份',
      'settings.msgNeedSyncFirst': '请先开启云同步并设置口令',
      'settings.msgMissingPassphrase': '缺少备份口令',
      'settings.msgNeedPassphrase': '请先设置备份口令',
      'settings.msgNeedPassphraseProof': '缺少备份口令，无法证明身份',
      'settings.msgSnapshotUploaded': '密文快照已上传（含 MAC）',
      'settings.msgUploadFailed': '上传失败：{e}',
      'settings.restoreFromCloud': '从云端恢复（换机）',
      'settings.restoreDeviceIdHint': '填写备份时那台设备的「应用标识」。同一台设备直接确定即可。',
      'settings.deviceIdLabel': '原设备应用标识',
      'settings.querySnapshot': '查询快照',
      'settings.msgNoSnapshot': '该标识下暂无云端快照',
      'settings.unknownTime': '未知时间',
      'settings.confirmRestore': '确认恢复？',
      'settings.restoreConfirmBody':
          '快照时间：{t}\n恢复会按记录去重追加，不会清空现有数据。',
      'settings.restoreAction': '恢复',
      'settings.msgRestored': '已从云端恢复 {n} 条记录（重复项已跳过）',
      'settings.msgRestoreFailed': '恢复失败：{e}',
      'settings.shareText': 'IBDers 本地备份',
      'settings.msgExported': '已导出 {p}',
      'settings.msgExportFailed': '导出失败：{e}',
      'settings.msgImportDone': '导入完成',
      'settings.msgImportFailed': '导入失败：{e}',
      'settings.operationFailed': '操作失败',
      'settings.processing': '处理中…',
      'settings.uploadSnapshot': '上传加密快照',
      'settings.exportPlainJson': '导出本地备份 JSON（明文）',
      'settings.exportPlainHint':
          '导出的 JSON 是明文，离开加密库后请勿长期留在聊天/网盘；传给医生前先核对内容。',
      'settings.importJson': '导入备份 JSON',
      'settings.deleteCloudCopy': '删除云端副本',
      'settings.backupGroup': '密文备份 / 恢复（可选）',
      'settings.backupGroupDesc':
          '病历默认只存在本机。这里做的是「手动密文快照」，不是实时多端同步；恢复为按记录去重追加，不会清空现有数据。',
      'settings.enableEncryptedBackup': '启用密文备份',
      'settings.encryptedBackupDesc': '需设置备份口令；服务端无法解密病历',
      // 系统推送
      'settings.pushGroup': '系统推送（可选）',
      'settings.pushGroupDesc':
          '远程推送默认关闭。开启后仅注册设备令牌（只绑本机 app_user_uuid，不强制登录），正文只给通用文案（如「您有一条用药提醒」），不携带药品/剂量/病历。可随时注销；不把推送做成登录门禁。',
      'settings.enablePush': '开启系统推送',
      'settings.pushOnStatus': '已开启 · 令牌 {t}…',
      'settings.pushOffStatus': '关闭时零远程注册；本地注射提醒不受影响',
      'settings.revokeToken': '注销设备令牌',
      'settings.testPush': '测试通用提醒',
      'settings.msgPushOn': '系统推送已开启（远程 opt-in，仅通用提醒）',
      'settings.msgPushOff': '系统推送已关闭并注销设备令牌',
      'settings.revokePushTitle': '注销推送设备？',
      'settings.revokePushBody':
          '将从服务端删除本机推送令牌（只绑 app_user_uuid，与登录无关）。\n本地提醒不受影响；可随时重新开启。',
      'settings.revokeAction': '注销',
      'settings.msgRevokeFailed': '注销失败',
      'settings.msgTokenRevoked': '设备令牌已注销',
      'settings.msgTestFailed': '测试失败：{e}',
      'settings.msgCloudCopyDeleted': '云端副本已删除，同步已关闭',
      'settings.msgDeleteFailed': '删除失败：{e}',
      // 诊断与排查
      'settings.diagnosticsGroup': '诊断（崩溃/性能）',
      'settings.anonymousDiagnostics': '允许匿名诊断上报',
      'settings.diagnosticsDesc': '默认关闭；关闭时数据只留本机，绝不上传。不含病历。',
      'settings.appIdentity': '应用标识（本机）',
      'settings.sqlCipherTitle': '本地库 SQLCipher',
      'settings.sqlCipherKeyGenerated': '已生成',
      'settings.sqlCipherKeyMissing': '缺失',
      'settings.sqlCipherSummary': 'provider={p} · key={k} · size={s}',
      // 手机号关联
      'settings.phoneLinked': '已关联手机号',
      'settings.linkPhone': '关联手机号（可选）',
      'settings.phoneLinkedFallback': '已关联',
      'settings.phoneLinkedDesc':
          '{p} · 仅用于换机恢复 / 多端密文同步，可随时注销。病历仍在本机。',
      'settings.linkPhoneDesc':
          '可选能力，不是登录墙。未关联也可完整使用本机功能；关联仅服务换机恢复与密文同步。',
      'settings.revokeLinkTitle': '注销关联？',
      'settings.revokeLinkBody':
          '将解除本机与手机号的关联（不影响本机病历）。\n云端密文副本需另行在「删除云端副本」中处理。',
      'settings.revokeLinkAction': '注销关联',
    },
    'en': <String, String>{
      // 注射提醒
      'settings.injectionLeadTitle': 'Injection reminder lead time',
      'settings.leadSameDay': 'Same day',
      'settings.leadDaysBefore': '{n} days before',
      'settings.msgInjectionRescheduled': 'Injection reminders rescheduled to {a}',
      'settings.injectionGroup': 'Injection reminders (local)',
      'settings.injectionGroupDesc':
          'Local notifications ({a}); works offline, no push required',
      // 用药提醒
      'settings.medicationTime': 'Medication reminder time',
      'settings.medicationGroup': 'Medication reminders (by dosing frequency)',
      'settings.medicationGroupDesc':
          'Reminds daily / every other day / weekly per frequency; no reminder when not needed; defaults to {h}:00 daily when frequency is unlabeled; notifications carry no drug name or dose',
      'settings.msgMedicationOn':
          'Medication reminders on (per dosing frequency; drugs without a frequency default to {h}:00 daily)',
      'settings.msgMedicationOff': 'Medication reminders off',
      'settings.msgMedicationTimeChanged':
          'Medication reminder time changed to {t}:00',
      // 复查提醒
      'settings.followupGroup': 'Follow-up reminders (custom)',
      'settings.followupGroupDesc':
          'Maintain follow-up items and dates; the home tab shows a countdown for the nearest one',
      'settings.followupEmpty':
          'No follow-up reminders yet; follow medical advice on items and frequency',
      'settings.msgFollowupAdded':
          'Follow-up reminder added ({d} 09:00); follow medical advice on items',
      // 解析工具
      'settings.aiParseGroup': 'AI parsing (optional)',
      'settings.aiParseDesc':
          'Uses the Skill when LLM_API_KEY is unset; otherwise falls back to the LLM when the Skill misses',
      'settings.clearCacheTooltip': 'Clear local Skill cache',
      'settings.clearCacheTitle': 'Clear local Skill cache?',
      'settings.clearCacheBody':
          'Deletes the locally cached parsing templates (lab data is untouched).\nThe next parse goes to the cloud and can be regenerated.',
      'settings.clearAction': 'Clear',
      'settings.msgCacheCleared': 'Local Skill cache cleared',
      'settings.parseQueueTitle': 'Parse review queue',
      'settings.parseQueueDesc':
          '{n} pending - reports that failed to parse or yielded no values',
      'settings.processedPdfTitle': 'Processed PDF list',
      'settings.processedPdfDesc':
          '{n} reports recorded - originals can be deleted, processing history is kept',
      'settings.dataCheckupTitle': 'Data checkup',
      'settings.dataCheckupDesc':
          '11 integrity checks: schema, review queue, overdue injections and monitoring, future dates, reference ranges ...',
      // 本机身份与备份
      'settings.localIdentity': 'This device',
      'settings.backupOn': 'Encrypted backup on',
      'settings.backupLocalOnly': 'On-device only - not backed up',
      'settings.setPassphrase': 'Set backup passphrase',
      'settings.passphraseHint':
          'Passphrase (stored on this device only, used to encrypt cloud backups)',
      'settings.ok': 'OK',
      'settings.msgBackupEnabled': 'Encrypted backup enabled',
      'settings.msgNeedSyncFirst':
          'Turn on cloud sync and set a passphrase first',
      'settings.msgMissingPassphrase': 'Missing backup passphrase',
      'settings.msgNeedPassphrase': 'Set a backup passphrase first',
      'settings.msgNeedPassphraseProof':
          'Missing backup passphrase; cannot verify identity',
      'settings.msgSnapshotUploaded': 'Encrypted snapshot uploaded (with MAC)',
      'settings.msgUploadFailed': 'Upload failed: {e}',
      'settings.restoreFromCloud': 'Restore from cloud (new device)',
      'settings.restoreDeviceIdHint':
          'Enter the App ID of the device that was backed up. On the same device, just confirm.',
      'settings.deviceIdLabel': 'Original device app ID',
      'settings.querySnapshot': 'Look up snapshots',
      'settings.msgNoSnapshot': 'No cloud snapshot for this ID',
      'settings.unknownTime': 'Unknown time',
      'settings.confirmRestore': 'Restore now?',
      'settings.restoreConfirmBody':
          'Snapshot time: {t}\nRestore appends records, skipping duplicates; existing data is never cleared.',
      'settings.restoreAction': 'Restore',
      'settings.msgRestored':
          'Restored {n} records from the cloud (duplicates skipped)',
      'settings.msgRestoreFailed': 'Restore failed: {e}',
      'settings.shareText': 'IBDers local backup',
      'settings.msgExported': 'Exported to {p}',
      'settings.msgExportFailed': 'Export failed: {e}',
      'settings.msgImportDone': 'Import complete',
      'settings.msgImportFailed': 'Import failed: {e}',
      'settings.operationFailed': 'Operation failed',
      'settings.processing': 'Working...',
      'settings.uploadSnapshot': 'Upload encrypted snapshot',
      'settings.exportPlainJson': 'Export local backup JSON (plain text)',
      'settings.exportPlainHint':
          'The exported JSON is plain text. Do not leave it in chat apps or cloud drives; review it before sending it to a doctor.',
      'settings.importJson': 'Import backup JSON',
      'settings.deleteCloudCopy': 'Delete cloud copy',
      'settings.backupGroup': 'Encrypted backup / restore (optional)',
      'settings.backupGroupDesc':
          'Medical records stay on this device by default. This is a manual encrypted snapshot, not real-time multi-device sync; restore appends records, skipping duplicates, and never clears existing data.',
      'settings.enableEncryptedBackup': 'Enable encrypted backup',
      'settings.encryptedBackupDesc':
          'Requires a backup passphrase; the server cannot decrypt your records',
      // 系统推送
      'settings.pushGroup': 'System push (optional)',
      'settings.pushGroupDesc':
          'Remote push is off by default. Enabling it only registers a device token (bound to this device app_user_uuid, no login required); notification bodies stay generic (for example: You have a medication reminder) and never carry drug, dose, or medical record data. You can revoke any time; push is never a login gate.',
      'settings.enablePush': 'Enable system push',
      'settings.pushOnStatus': 'Enabled - token {t}...',
      'settings.pushOffStatus':
          'When off, no remote registration at all; local injection reminders are unaffected',
      'settings.revokeToken': 'Revoke device token',
      'settings.testPush': 'Send test reminder',
      'settings.msgPushOn':
          'System push enabled (remote opt-in, generic reminders only)',
      'settings.msgPushOff':
          'System push disabled and device token revoked',
      'settings.revokePushTitle': 'Revoke push device?',
      'settings.revokePushBody':
          'Removes this device push token from the server (bound only to app_user_uuid, unrelated to login).\nLocal reminders are unaffected; you can re-enable any time.',
      'settings.revokeAction': 'Revoke',
      'settings.msgRevokeFailed': 'Revoke failed',
      'settings.msgTokenRevoked': 'Device token revoked',
      'settings.msgTestFailed': 'Test failed: {e}',
      'settings.msgCloudCopyDeleted': 'Cloud copy deleted; sync turned off',
      'settings.msgDeleteFailed': 'Delete failed: {e}',
      // 诊断与排查
      'settings.diagnosticsGroup': 'Diagnostics (crash / performance)',
      'settings.anonymousDiagnostics': 'Allow anonymous diagnostics',
      'settings.diagnosticsDesc':
          'Off by default; when off, data stays on this device and is never uploaded. No medical records.',
      'settings.appIdentity': 'App ID (this device)',
      'settings.sqlCipherTitle': 'Local SQLCipher database',
      'settings.sqlCipherKeyGenerated': 'generated',
      'settings.sqlCipherKeyMissing': 'missing',
      'settings.sqlCipherSummary': 'provider={p} - key={k} - size={s}',
      // 手机号关联
      'settings.phoneLinked': 'Phone linked',
      'settings.linkPhone': 'Link phone (optional)',
      'settings.phoneLinkedFallback': 'Linked',
      'settings.phoneLinkedDesc':
          '{p} - only for device-transfer restore and multi-device encrypted sync; revocable any time. Records stay on this device.',
      'settings.linkPhoneDesc':
          'Optional, never a login wall. All on-device features work without it; linking only serves device-transfer restore and encrypted sync.',
      'settings.revokeLinkTitle': 'Unlink phone?',
      'settings.revokeLinkBody':
          'Unlinks this device from the phone number (local records are unaffected).\nTo remove the cloud copy, use Delete cloud copy separately.',
      'settings.revokeLinkAction': 'Unlink',
    },
  };
}