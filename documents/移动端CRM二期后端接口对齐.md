# 移动端 CRM 二期后端接口对齐

所有路径以 `/api` 为前缀，成功响应为 `{ "code": 0, "message": "ok", "data": ... }`。分页查询使用 `page`（从 1 开始）和 `size`（默认 20、最大 100），返回 `data: { total, page, size, items }`。金额字段使用整数分。

## 客户

- `GET/POST /crm/customers`：现有列表、新增接口。
- `PUT /crm/customers/{customerId}`：完整更新客户资料。请求字段与新增相同，包括 `name`、`category`（`PERSON`/`COMPANY`）、`business`、`memberTier`、`memberExpiresAt`、`maskedContact`、`remark`、`linkedMallMemberId`、`linkedTicketCardId`。负责人及组织字段仅允许具有全范围权限的用户改动。
- `GET /crm/customers/{customerId}/mall-orders?page=1&size=20`：`items` 含 `orderNumber`/`orderNo`、`productSummary`/`itemSummary`、`amountFen`、`orderedAt`/`createdAt`、`status`、`id`、`customerId`。
- `GET /crm/customers/{customerId}/ticket-pass`：`data` 含 `cardId`/`cardNo`/`id`、`tier`、`validFrom`、`validUntil`、`totalCount`、`usedCount`、`remainingCount`、`history`/`usages`；未关联真实年卡时为 `null`。使用记录含 `eventName`、`usedAt`、`activityId`。
- `GET /crm/customers/{customerId}/benefits`：现有权益列表，`used` 与 `total` 可计算剩余数量，`serviceStatus` 为履约状态。
- `POST /crm/benefits/{benefitId}/redeem`：可选 JSON `{ "activityId": 1, "note": "..." }`。核销权益、写流水和更新已关联的真实年卡次数在同一事务中完成。
- `GET /crm/customers/{customerId}/benefit-redemptions?page=1&size=20`：`items` 含 `benefitName`/`benefitTitle`、`redeemedAt`、`operatorName`、`activityName`/`activityTitle`、`note` 及对应 ID。移动端提交核销时使用 `activityTitle`，V27 起随流水持久化。
- 客户业务记录 `GET /crm/customers/{customerId}/activities`、`POST /crm/activities` 为现有接口。新版移动端使用 `PUT /crm/activities/{activityId}`，提交 `customerId`、`title`、`date`、`status`、`participantIds`、`note`；审核客户范围及参与员工状态后原子更新。旧版 `PUT /crm/activities/{activityId}/progress` 继续可用。
- `GET /crm/customers/{customerId}/audit?page=1&size=20`：从统一 `operation_audits` 返回有权限的客户操作记录，包含 `action`、`operatorName`、`createdAt`、`summary`、`source`。

## 线下订单与客户服务申请（移动端正式接口）

本地已同步到远程 `main` 的 590ff37。移动端 `ApiCrmGateway` 实际调用：

- `GET/POST /crm/customers/{customerId}/offline-orders`，`PUT /crm/customers/{customerId}/offline-orders/{orderId}`。新增与修改请求字段为 `referenceNo`、`summary`、`date`（YYYY-MM-DD）、`amountFen`、`note`。返回 `id`、上述字段、`status`、`operatorId`、`operatorName`；列表返回 `items`、`total`、`page`、`size`。只能修改待审核单据，不能将线下订单冒充已支付商城订单。
- `GET/POST /crm/customers/{customerId}/service-requests`。提交字段为 `type`、`targetId`、`reason`；只接受 `BENEFIT_CONFIG`、`REDEMPTION_REVERSAL`、`TICKET_RENEWAL`。新增权益配置允许空 `targetId`，纠错须指向该客户核销流水，续期须指向该客户真实关联的年卡。返回 `id`、`type`、`targetId`、`reason`、`status`、`operatorId`、`operatorName`、`createdAt`、`source`、审核信息；列表同样分页。提交后仅生成 `PENDING` 记录，不立即变更权益或年卡。

管理端现有客户端使用 `GET /crm/offline-orders`、`GET /crm/offline-orders/{id}`、`POST /crm/offline-orders/{id}/review`，以及对应的 `/crm/service-requests` 路径。列表支持 `status`、`type`（仅服务申请）、`keyword`、`page`、`size`。详情包含审核版本、提交/审核历史与附件列表。审批请求为 `version`、`decision`（`APPROVE`/`REJECT`）、`reason`；权益配置通过时另传 `quantity`，新增权益还传 `benefitName`；年卡续期通过时传 `validUntil`。核销纠错通过时必须填写原因。后端在事务中执行变更并递增版本，阻止重复审核和申请人自审。当前审核权限授予创始人，其他岗位需按实际组织授权配置。

数据库沿用远程已合并的 V25/V26 表结构。新增 V27 仅放宽权益配置空目标的约束，并补充续期申请、审核权限。操作记录写入现有 `operation_audits`；线下订单审核通过只代表业务审核，不代表已收款，因此不会自动计入实际营收。商城/票务来源表仍需可信同步，老师的 Excel 模板尚未在仓库中提供，导入字段映射和外部身份归属需要实际模板与来源数据。

当前本地代码及测试已对齐这些请求和审核路径；部署状态未核实，不能据本地测试认定线上已部署。

最新版移动端还调用 `/crm/customers/{id}/candidates`、`/links`、`/owner`。当前商城会员及票务年卡来源表没有可信的客户身份归属字段，后端不能安全地提供候选和关联操作；需先由商城/票务同步提供稳定的客户匹配键及归属校验规则。旧版客户编辑接口可校验来源编号存在和关联唯一性，但不等于身份已核实。
## 员工与合同

- `GET/POST /hr/employees`：现有员工档案接口。`GET /hr/employees?contractExpiringDays=30` 仅筛选在职员工且合同结束日期在今天至未来 30 天内，`total` 为筛选后的总数。
- `GET /hr/employees/{employeeId}/activities`：现有员工参与业务记录。
- `GET /hr/employees/{employeeId}/contracts?page=1&size=20`：返回分页合同材料，包含 `id`、`employeeId`、`fileName`、`fileType`、`uploadedAt`、`status`/`archiveStatus`、`downloadUrl`/`url`。
- `POST /hr/employees/{employeeId}/contracts`：`multipart/form-data`，文件字段 `file`。仅接受 PDF、DOC、DOCX、JPG、JPEG、PNG，最大 15 MB。成功后返回同一合同 DTO，归档状态更新为 `ARCHIVED`。
- `GET /hr/employees/{employeeId}/contracts/{fileId}/content`：`url` 所指向的受权限校验文件内容接口，需带登录令牌。

合同二进制内容目前保存在 PostgreSQL `BYTEA` 字段中，属于实际持久化存储。对象存储可作为后续替换实现。`downloadUrl` 是 2 分钟有效的绝对签名地址，供移动端系统浏览器打开；下载时重新检查签名、账号状态、授权版本、合同访问权限和员工可见范围。`url` 仍是需要 Bearer 令牌的 API 路径。上传额外要求 `hr:write`。
