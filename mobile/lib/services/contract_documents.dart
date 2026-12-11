import 'dart:io';

import 'package:flutter/services.dart';

/// A private temporary copy returned by Android's Storage Access Framework.
/// The caller owns it and must release it after upload or cancellation.
class PickedContractDocument {
  const PickedContractDocument({
    required this.path,
    required this.name,
    required this.size,
  });

  final String path;
  final String name;
  final int size;

  Future<void> release() async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Android also manages the private app cache. Cleanup must not mask a
      // successful upload or an original upload exception.
    }
  }
}

/// Contract selection and URL opening use Android framework APIs, not pub
/// plugins. The project's existing HTTP gateway still owns the upload request.
class ContractDocuments {
  const ContractDocuments();

  static const channel = MethodChannel('pandora/contract_documents');
  static const maxBytes = 15 * 1024 * 1024;
  static const extensions = {'pdf', 'doc', 'docx', 'jpg', 'jpeg', 'png'};

  Future<PickedContractDocument?> pick() async {
    final data = await channel.invokeMapMethod<String, Object?>('pickContract');
    if (data == null) {
      return null;
    }
    final path = data['path'];
    final name = data['name'];
    final size = data['size'];
    if (path is! String || path.isEmpty || name is! String || size is! int) {
      throw PlatformException(code: 'INVALID_FILE', message: '系统返回的合同文件信息不完整');
    }
    final file = PickedContractDocument(path: path, name: name, size: size);
    if (!name.contains('.') || !extensions.contains(name.split('.').last.toLowerCase()) ||
        size <= 0 || size > maxBytes) {
      await file.release();
      throw PlatformException(code: 'INVALID_FILE', message: '请选择不超过 15 MB 的有效 PDF、Word 或图片文件');
    }
    return file;
  }

  Future<void> open(Uri uri) async {
    if (!{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      throw PlatformException(code: 'INVALID_URL', message: '服务端未提供有效的授权文件地址');
    }
    final opened = await channel.invokeMethod<bool>('openDocumentUrl', {'url': uri.toString()});
    if (opened != true) {
      throw PlatformException(code: 'OPEN_FAILED', message: '无法打开合同文件');
    }
  }
}
