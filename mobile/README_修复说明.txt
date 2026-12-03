CRM 二期测试异步等待修复补丁

覆盖路径：test/crm_phase2_test.dart

原因：客户详情页通过 FutureBuilder 并发加载商城订单、演出年卡、权益和履约流水。
原测试在 pumpAndSettle 后立即断言，未显式推进测试时钟等待异步 Future 完成，
导致动态生成的“会员权益与服务履约”等区块尚未进入 widget tree。

本补丁只调整该 widget test 的等待步骤，不删除断言、不屏蔽业务功能，也不改动生产页面。

覆盖后运行：
flutter test test/crm_phase2_test.dart --reporter expanded
flutter test --reporter expanded
