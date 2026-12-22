import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// R14-18：报告拍照的体积上限，与 PRD §4.3「单文件 20MB」一致。
const int kReportCaptureMaxBytes = 20 * 1024 * 1024;

/// 相机直出图片的可接受扩展名（不含 pdf/txt：那两条走文件选择器）。
const Set<String> kReportCaptureExtensions = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'heic',
  'heif',
};

/// 一张待解析的报告照片：文件名 + 原始字节。
class ReportCapture {
  const ReportCapture({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// 拍照链路的可预期失败（用户能看到的原因），不吞异常。
class ReportCaptureException implements Exception {
  const ReportCaptureException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 相机抽象：页面只依赖它，测试注入假实现，生产用 [CameraReportPicker]。
abstract class ReportImagePicker {
  /// 返回 null 表示用户取消（不算错误）。
  Future<ReportCapture?> pickPhoto();
}

/// 生产实现：走系统相机，压缩到长边 2400、质量 88，超限直接报错不静默截断。
class CameraReportPicker implements ReportImagePicker {
  CameraReportPicker({
    ImagePicker? picker,
    DateTime Function()? now,
    this.maxBytes = kReportCaptureMaxBytes,
  })  : _picker = picker ?? ImagePicker(),
        _now = now ?? DateTime.now;

  final ImagePicker _picker;
  final DateTime Function() _now;
  final int maxBytes;

  @override
  Future<ReportCapture?> pickPhoto() async {
    final XFile? shot;
    try {
      shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 2400,
        imageQuality: 88,
        preferredCameraDevice: CameraDevice.rear,
      );
    } catch (e) {
      throw ReportCaptureException('无法打开相机：$e');
    }
    if (shot == null) return null;

    final Uint8List bytes;
    try {
      bytes = await shot.readAsBytes();
    } catch (e) {
      throw ReportCaptureException('读不到相机照片：$e');
    }
    final issue = captureIssue(bytes, maxBytes: maxBytes);
    if (issue != null) throw ReportCaptureException(issue);
    return ReportCapture(
      name: captureFileName(shot.path, _now()),
      bytes: bytes,
    );
  }
}

/// 照片本身的合法性：空文件与超限都算失败，并给出可读原因。
String? captureIssue(Uint8List bytes, {int maxBytes = kReportCaptureMaxBytes}) {
  if (bytes.isEmpty) return '相机没有返回图片内容，请重新拍一张';
  if (bytes.length > maxBytes) {
    return '照片太大（${captureSizeLabel(bytes.length)}），上限 20 MB，请重拍或改用手选文件';
  }
  return null;
}

/// 统一命名：`camera_20261222_093015.jpg`。扩展名认不出时落 jpg。
String captureFileName(String path, DateTime at) {
  final dot = path.lastIndexOf('.');
  final raw = dot >= 0 ? path.substring(dot + 1).toLowerCase() : '';
  final ext = kReportCaptureExtensions.contains(raw) ? raw : 'jpg';
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${at.year}${two(at.month)}${two(at.day)}_'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  return 'camera_$stamp.$ext';
}

/// 体积文案：KB/MB 各一档，够用户判断是否超限。
String captureSizeLabel(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
