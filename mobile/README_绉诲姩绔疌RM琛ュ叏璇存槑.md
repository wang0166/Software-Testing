# 移动端 CRM / 人员档案补全说明

本补丁基于当前上传的 Flutter 移动端项目及此前已合并的公司导航、任务提示和交接页面修改。
仅修改移动端代码，不包含后端或管理员 Web 端代码。

## 本次移动端补全

### 客户 CRM
- 新增统一的客户档案新增/编辑表单。
- 可编辑客户名称、客户类型、主要业务、会员等级、会员有效期、商城会员关联编号、演出年卡关联编号及备注。
- 客户 360° 页面增加商城订单列表（订单号、商品摘要、时间、状态、金额）。
- 增加演出年卡详情、有效期、已用/剩余次数及历史场次。
- 增加权益核销历史，展示核销时间、操作人、对应活动和备注。
- 权益核销后刷新权益余额和履约流水。
- 会员过期状态按有效期日期显示。
- 不在移动端编辑或明文缓存完整敏感联系方式。

### 员工档案
- 增加 30 天内合同到期提醒卡片，可点击筛选到期员工。
- 员工档案详情增加劳动合同材料列表。
- 支持选择 PDF、DOC、DOCX、JPG、JPEG、PNG 文件并上传。
- 支持打开服务端返回的授权文件 URL。
- 上传后更新页面归档状态。
- 员工业务参与记录保留负责人、参与人员、业务类型、时间及进度。
- 商城订单、权益核销、合同材料和业务活动接口请求最近 20 条，避免详情页一次性拉取全部历史记录。
- 合同文件限制为 15 MB，支持 PDF、Word 和常见图片格式。

### 演示模式
- DemoCrmGateway 增加虚构的商城订单、演出年卡使用记录、权益履约流水及合同材料元数据。
- 演示模式上传合同只在内存中记录文件名和归档状态，不会上传真实合同文件，也不会持久化。
- 演示模式数据在应用进程结束后会重置。

## 需要的依赖

新增：
- `file_picker: ^8.1.7`
- `url_launcher: ^6.3.1`

覆盖代码后，在 `mobile` 项目根目录执行：

```bash
flutter pub get
flutter analyze
flutter test --reporter expanded
```

`pubspec.lock` 会由 `flutter pub get` 根据当前 Flutter/Dart 环境更新。

## 真实 API 模式需要后端提供的接口

本补丁只实现移动端调用方和演示数据。项目原有 `ApiCrmGateway` 注释已说明 CRM V2 接口并未在现有后端实现。真实 API 模式需要后端按项目统一响应信封返回 `code: 0` 和 `data`。

| 方法 | 路径 | 用途 |
|---|---|---|
| PUT | `/crm/customers/{customerId}` | 更新客户档案，返回含 id 的完整客户对象 |
| GET | `/crm/customers/{customerId}/mall-orders` | 返回 `data` 数组或 `data.items` |
| GET | `/crm/customers/{customerId}/ticket-pass` | 返回年卡对象；没有年卡时 `data: null` |
| GET | `/crm/customers/{customerId}/benefit-redemptions` | 返回权益核销流水 |
| GET | `/hr/employees/{employeeId}/contracts` | 返回合同材料列表 |
| POST | `/hr/employees/{employeeId}/contracts` | multipart/form-data，文件字段名 `file` |

建议响应字段：

- 商城订单：`id, customerId, orderNo, itemSummary, createdAt, status, amountFen`。
- 演出年卡：`id, cardNo, tier, status, validFrom, validUntil, usedCount, totalCount, usages`。
- 年卡场次：`id, eventTitle, usedAt, venue, status`。
- 权益核销：`id, benefitId, benefitTitle, redeemedAt, operatorName, activityTitle, note`。
- 合同材料：`id, employeeId, fileName, fileType, uploadedAt, status, downloadUrl`。

`downloadUrl` 应为经过服务端授权、带有效期的 HTTPS 地址；不要在客户端拼接或猜测合同文件地址。服务端必须再次校验当前用户的数据权限，不能依赖移动端隐藏按钮。

## 验证说明

当前执行环境未安装 Flutter/Dart SDK，因此没有在此环境执行 `flutter analyze` 或 `flutter test`，不宣称已通过编译。覆盖后请先执行上述三条命令，再使用 Pandora Pixel6 模拟器进行交互验收。
