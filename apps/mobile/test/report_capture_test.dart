import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/parse/report_capture.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

class _FakeLabRepository extends LabRepository {
  @override
  Future<String> insert({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async =>
      'lab-camera-1';
}

class _FakeCamera implements ReportImagePicker {
  _FakeCamera({this.capture, this.error});

  final ReportCapture? capture;
  final Object? error;
  int calls = 0;

  @override
  Future<ReportCapture?> pickPhoto() async {
    calls++;
    if (error != null) throw error!;
    return capture;
  }
}

Future<void> _pumpEntry(WidgetTester tester, LabEntryPage page) async {
  tester.view.physicalSize = const Size(390, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump();
}

void main() {
  group('R14-18 照片校验与命名', () {
    test('空字节与超限都被拒绝，给出可读原因', () {
      expect(captureIssue(Uint8List(0)), '相机没有返回图片内容，请重新拍一张');
      expect(captureIssue(Uint8List(10)), isNull);
      final big = Uint8List(kReportCaptureMaxBytes + 1);
      final issue = captureIssue(big);
      expect(issue, isNotNull);
      expect(issue, contains('上限 20 MB'));
      expect(captureIssue(Uint8List(kReportCaptureMaxBytes)), isNull);
      expect(captureIssue(Uint8List(10), maxBytes: 5), contains('照片太大'));
    });

    test('文件名统一成 camera_时间戳.扩展名', () {
      final at = DateTime(2026, 12, 22, 9, 30, 15);
      expect(captureFileName('/tmp/a.JPG', at), 'camera_20261222_093015.jpg');
      expect(captureFileName('/tmp/b.png', at), 'camera_20261222_093015.png');
      expect(captureFileName('no-extension', at), 'camera_20261222_093015.jpg');
      expect(captureFileName('/tmp/c.txt', at), 'camera_20261222_093015.jpg');
      expect(captureFileName('/tmp/d.heic', at), 'camera_20261222_093015.heic');
    });

    test('体积文案分 KB / MB 两档', () {
      expect(captureSizeLabel(512), '1 KB');
      expect(captureSizeLabel(1024 * 1024), '1.0 MB');
      expect(captureSizeLabel(20 * 1024 * 1024), '20.0 MB');
    });
  });

  group('R14-18 拍照入口', () {
    testWidgets('点「拍照」拿到照片后显示文件名与来源', (tester) async {
      final camera = _FakeCamera(
        capture: ReportCapture(
          name: 'camera_20261222_093015.jpg',
          bytes: Uint8List.fromList(List.filled(64, 1)),
        ),
      );
      await _pumpEntry(
          tester, LabEntryPage(labRepo: _FakeLabRepository(), camera: camera));

      final button = find.widgetWithText(OutlinedButton, '拍照');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(camera.calls, 1);
      expect(find.textContaining('camera_20261222_093015.jpg'), findsOneWidget);
      expect(find.textContaining('相机拍摄'), findsOneWidget);
    });

    testWidgets('用户取消时不报错、不留附件', (tester) async {
      final camera = _FakeCamera();
      await _pumpEntry(
          tester, LabEntryPage(labRepo: _FakeLabRepository(), camera: camera));

      final button = find.widgetWithText(OutlinedButton, '拍照');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(camera.calls, 1);
      expect(find.textContaining('已选：'), findsNothing);
      expect(find.textContaining('无法打开相机'), findsNothing);
    });

    testWidgets('相机报错时显示可读原因，不静默失败', (tester) async {
      final camera =
          _FakeCamera(error: const ReportCaptureException('无法打开相机：权限被拒绝'));
      await _pumpEntry(
          tester, LabEntryPage(labRepo: _FakeLabRepository(), camera: camera));

      final button = find.widgetWithText(OutlinedButton, '拍照');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('无法打开相机：权限被拒绝'), findsOneWidget);
      expect(find.textContaining('已选：'), findsNothing);
    });
  });
}
