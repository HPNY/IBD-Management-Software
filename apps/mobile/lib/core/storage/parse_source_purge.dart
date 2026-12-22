/// B4 / P0-5：解析（无论成功失败）结束后删除云端 PDF 原件。
///
/// 背景：此前只有解析成功才删原件，失败/超时路径完全没删 —— 用户看到的是
/// 「解析失败」，但 PDF 仍留在服务器上，属于 PHI 残留。服务端 sweep 只能
/// 在保留期（默认 24h）后兜底，客户端侧必须自己删干净。
///
/// 为什么是顶层函数 + 回调注入，而不是一个类：Dart 没有结构化类型，不能把
/// IbdApiClient 传给抽象接口参数（要 `implements` 就得改
/// core/api/ibd_api_client.dart）。用回调注入后，测试侧传纯 Dart 闭包即可，
/// 不需要 mock 框架，也不需要构造真实的 IbdApiClient。
library;

/// 解析流程结束后删除该 job 的云端原件。
///
/// - [success] 仅用于区分日志语义，**不改变「都删」的行为**：失败路径删除是
///   隐私要求，不是可选优化。
/// - [deleteSource] 传 `IbdApiClient.deleteParseSource`（带 job 归属校验）。
///   其返回值被忽略：false 表示服务端认为本来就没删干净/已删，同样视为完成。
/// - [objectKey] 以 `inline://` 开头表示原件从未落云端（本地快速通道/内联提交），
///   直接返回，不调接口。
/// - **永不抛异常**：删除失败不能阻断填表流程（调用点在 try/finally 的关键路径
///   上，抛出去会吞掉真正的解析结果）。失败由服务端 sweep 在保留期后兜底。
Future<void> purgeAfterParse({
  required bool success,
  required String jobId,
  required String objectKey,
  required Future<bool> Function(String jobId) deleteSource,
}) async {
  if (objectKey.startsWith('inline://')) return;
  try {
    await deleteSource(jobId);
  } catch (_) {
    // 删除失败不阻断填表；服务端 sweep 会在保留期后兜底。
    // 这里不 rethrow 是有意的：调用点在解析流程的关键路径上。
    // success 仅用于调用方可读性，两条路径都删，行为一致。
  }
}
