import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/storage/parse_source_purge.dart';

/// B4 裁定 7：解析结束后删原件的纯 Dart 单测。
///
/// 覆盖三条路径：成功、失败、抛异常 —— 三者都必须调用 deleteSource。
/// 此前只有成功路径删原件，失败/超时路径完全漏删（P0-5）。
void main() {
  test('解析成功：调用 deleteSource 且只调一次', () async {
    final calls = <String>[];
    await purgeAfterParse(
      success: true,
      jobId: 'job-1',
      objectKey: 'parse/report.pdf',
      deleteSource: (id) async {
        calls.add(id);
        return true;
      },
    );
    expect(calls, ['job-1']);
  });

  test('解析失败：同样必须调用 deleteSource（隐私要求）', () async {
    final calls = <String>[];
    await purgeAfterParse(
      success: false,
      jobId: 'job-2',
      objectKey: 'parse/report.pdf',
      deleteSource: (id) async {
        calls.add(id);
        return true;
      },
    );
    expect(calls, ['job-2']);
  });

  test('deleteSource 抛异常：吞掉异常、不阻断填表', () async {
    final calls = <String>[];
    await expectLater(
      purgeAfterParse(
        success: false,
        jobId: 'job-3',
        objectKey: 'parse/report.pdf',
        deleteSource: (id) async {
          calls.add(id);
          throw StateError('network down');
        },
      ),
      completes,
    );
    expect(calls, ['job-3']);
  });

  test('deleteSource 返回 false（服务端认为已删）：不抛异常', () async {
    await expectLater(
      purgeAfterParse(
        success: true,
        jobId: 'job-4',
        objectKey: 'parse/report.pdf',
        deleteSource: (id) async => false,
      ),
      completes,
    );
  });

  test('inline:// 从未落云端：不调 deleteSource', () async {
    final calls = <String>[];
    await purgeAfterParse(
      success: true,
      jobId: 'job-5',
      objectKey: 'inline://local-only',
      deleteSource: (id) async {
        calls.add(id);
        return true;
      },
    );
    expect(calls, isEmpty);
  });
}
