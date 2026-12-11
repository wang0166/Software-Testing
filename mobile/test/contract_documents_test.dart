import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/contract_documents.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const documents = ContractDocuments();

  tearDown(() {
    messenger.setMockMethodCallHandler(ContractDocuments.channel, null);
  });

  test('取消系统文件选择不创建合同材料', () async {
    messenger.setMockMethodCallHandler(ContractDocuments.channel, (call) async {
      expect(call.method, 'pickContract');
      return null;
    });
    expect(await documents.pick(), isNull);
  });

  test('合同文件桥接返回文件信息且可释放临时文件', () async {
    final directory = await Directory.systemTemp.createTemp('pandora_contract_test_');
    addTearDown(() async { await directory.delete(recursive: true); });
    final file = await File('${directory.path}${Platform.pathSeparator}demo.pdf')
        .writeAsString('fictional contract');
    messenger.setMockMethodCallHandler(ContractDocuments.channel, (call) async {
      expect(call.method, 'pickContract');
      return {'path': file.path, 'name': '演示合同.pdf', 'size': 18};
    });
    final picked = (await documents.pick())!;
    expect(picked.name, '演示合同.pdf');
    expect(picked.path, file.path);
    await picked.release();
    expect(await file.exists(), isFalse);
  });

  test('拒绝超出15MB的合同并清理临时文件', () async {
    final directory = await Directory.systemTemp.createTemp('pandora_contract_test_');
    addTearDown(() async { await directory.delete(recursive: true); });
    final file = await File('${directory.path}${Platform.pathSeparator}demo.pdf')
        .writeAsString('fictional contract');
    messenger.setMockMethodCallHandler(ContractDocuments.channel, (_) async => {
      'path': file.path, 'name': 'demo.pdf', 'size': ContractDocuments.maxBytes + 1,
    });
    await expectLater(documents.pick(), throwsA(isA<PlatformException>()));
    expect(await file.exists(), isFalse);
  });

  test('仅将有效HTTP或HTTPS文件地址传递给原生打开接口', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(ContractDocuments.channel, (call) async {
      calls++;
      expect(call.method, 'openDocumentUrl');
      expect(call.arguments, {'url': 'https://example.com/demo.pdf'});
      return true;
    });
    await expectLater(documents.open(Uri.parse('file:///demo.pdf')), throwsA(isA<PlatformException>()));
    expect(calls, 0);
    await documents.open(Uri.parse('https://example.com/demo.pdf'));
    expect(calls, 1);
  });
}
