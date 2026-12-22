import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/backup/backup_service.dart';
import 'package:ibd_mobile/core/export/data_exporter.dart';
import 'package:ibd_mobile/core/export/export_naming.dart';

void main() {
  group('备份与导出命名约定（V13-42）', () {
    test('JSON 备份文件名 = ibders_backup_<yyyy-MM-ddTHH-mm-ss>.json', () {
      final name = ExportNaming.backupFileName(DateTime(2026, 12, 22, 9, 5, 3));
      expect(name, 'ibders_backup_2026-12-22T09-05-03.json');
      expect(
        RegExp(r'^ibders_backup_\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}\.json$')
            .hasMatch(name),
        isTrue,
      );
      // 各字段补零，跨平台文件名不含冒号
      expect(ExportNaming.backupFileName(DateTime(2026, 1, 2, 3, 4, 5)),
          'ibders_backup_2026-01-02T03-04-05.json');
      expect(name.contains(':'), isFalse);
    });

    test('CSV 导出目录名与归档目录按同一时间戳规则', () {
      final t = DateTime(2026, 12, 22, 9, 5, 3);
      expect(ExportNaming.exportFolderName(t),
          'ibders_export_2026-12-22T09-05-03');
      expect(ExportNaming.monthDir(t), '2026-12');
      expect(ExportNaming.monthDir(DateTime(2026, 1, 9)), '2026-01');
    });

    test('同秒同名、跨秒不同名', () {
      final a = DateTime(2026, 12, 22, 9, 5, 3);
      final b = DateTime(2026, 12, 22, 9, 5, 4);
      expect(ExportNaming.backupFileName(a), ExportNaming.backupFileName(a));
      expect(ExportNaming.backupFileName(a),
          isNot(ExportNaming.backupFileName(b)));
    });

    test('恢复可读性契约：格式标识、版本与顶层键', () {
      expect(ExportNaming.backupFormat, 'ibders.backup.v2');
      expect(ExportNaming.legacyBackupFormat, 'ibders.backup.v1');
      expect(ExportNaming.backupSchemaVersion, 2);
      expect(ExportNaming.backupTopLevelKeys, hasLength(17));
      expect(ExportNaming.backupTopLevelKeys.toSet(), hasLength(17));
      // 元字段不算记录表，恢复脚本不应对它们做行数统计
      for (final meta in [
        'format',
        'schemaVersion',
        'exportedAt',
        'appUserId'
      ]) {
        expect(ExportNaming.backupTopLevelKeys.contains(meta), isFalse);
      }
      expect(ExportNaming.backupTopLevelKeys, contains('todos'));
      expect(ExportNaming.backupTopLevelKeys, contains('processedPdfLog'));
      // BackupService 暴露同一份常量，避免两处漂移
      expect(BackupService.backupFormat, ExportNaming.backupFormat);
      expect(BackupService.backupTopLevelKeys, ExportNaming.backupTopLevelKeys);
      expect(
        BackupService.backupFileName(DateTime(2026, 12, 22, 9, 5, 3)),
        ExportNaming.backupFileName(DateTime(2026, 12, 22, 9, 5, 3)),
      );
    });

    test('CSV 目录内固定 5 个文件，导出器与约定一致', () {
      expect(ExportNaming.csvTableFiles, hasLength(5));
      expect(DataExporter.csvTableFiles, ExportNaming.csvTableFiles);
      expect(DataExporter.exportFormat, ExportNaming.exportFormat);
      expect(
          ExportNaming.csvTableFiles.every((f) => f.endsWith('.csv')), isTrue);
      expect(ExportNaming.exportFormat, 'ibders.export.v1');
    });

    test('约定文档存在且明确不做 PDF/DOCX/zip', () {
      final doc = File('../../docs/backup-export-convention.md');
      expect(doc.existsSync(), isTrue,
          reason: '缺少 docs/backup-export-convention.md');
      final text = doc.readAsStringSync();
      expect(text, contains('ibders_backup_'));
      expect(text, contains('ibders_export_'));
      expect(text, contains('IBDers备份/'));
      expect(text, contains('不生成 PDF'));
      expect(text, contains('不生成 DOCX'));
      expect(text, contains('不生成压缩包'));
    });
  });
}
