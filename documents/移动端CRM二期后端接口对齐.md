# 移动端 CRM 二期后端接口对齐

所有路径以 `/api` 为前缀，成功响应为 `{ "code": 0, "message": "ok", "data": ... }`。分页查询使用 `page`（从 1 开始）和 `size`（默认 20、最大 100），返回 `data: { total, page, size, items }`。金额字段使用整数分。

## 客户

- `GET/POST /crm/customers`：现有列表、新增接口。
- `PUT /crm/customers/{customerId}`：完整更新客户资料。请求字段与新增相同，包括 `name`、`category`（`PERSON`/`COMPANY`）、`business`、`memberTier`、`memberExpiresAt`、`maskedContact`、`remark`、`linkedMallMemberId`、`linkedTicketCardId`。负责人及组织字段仅允许具有全范围权限的用户改动。
- `GET /crm/customers/{customerId}/mall-orders?page=1&size=20`：`items` 含 `orderNumber`、`productSummary`、`amountFen`、`orderedAt`、`status`。
- `GET /crm/customers/{customerId}/ticket-pass`：`data` 含 `cardId`、`tier`、`validFrom`、`validUntil`、`totalCount`、`usedCount`、`remainingCount`、`history`；未关联真实年卡时为 `null`。`history` 含 `eventName`、`usedAt`、`activityId`。
- `GET /crm/customers/{customerId}/benefits`：现有权益列表，`used` 与 `total` 可计算剩余数量，`serviceStatus` 为履约状态。
- `POST /crm/benefits/{benefitId}/redeem`：可选 JSON `{ "activityId": 1, "note": "..." }`。核销权益、写流水和更新已关联的真实年卡次数在同一事务中完成。
- `GET /crm/customers/{customerId}/benefit-redemptions?page=1&size=20`：`items` 含 `benefitName`、`redeemedAt`、`operatorName`、`activityName`、`note` 及对应 ID。
- 客户业务记录 `GET /crm/customers/{customerId}/activities`、`POST /crm/activities` 为现有接口。

商城会员编号须存在于 `crm_mall_members`，年卡编号须存在于 `crm_ticket_passes`，否则新增或编辑客户返回 400。商城和票务系统需要向这些来源表同步会员、订单、年卡资料；本后端目前没有连接外部商城或票务服务，不能凭客户手填编号产生订单或年卡数据。

## 员工与合同

- `GET/POST /hr/employees`：现有员工档案接口。`GET /hr/employees?contractExpiringDays=30` 仅筛选在职员工且合同结束日期在今天至未来 30 天内，`total` 为筛选后的总数。
- `GET /hr/employees/{employeeId}/activities`：现有员工参与业务记录。
- `GET /hr/employees/{employeeId}/contracts?page=1&size=20`：返回分页合同材料，包含 `id`、`fileName`、`uploadedAt`、`archiveStatus`、`url`。
- `POST /hr/employees/{employeeId}/contracts`：`multipart/form-data`，文件字段 `file`。仅接受 PDF、DOC、DOCX、JPG、JPEG、PNG，最大 15 MB。成功后返回同一合同 DTO，归档状态更新为 `ARCHIVED`。
- `GET /hr/employees/{employeeId}/contracts/{fileId}/content`：`url` 所指向的受权限校验文件内容接口，需带登录令牌。

合同二进制内容目前保存在 PostgreSQL `BYTEA` 字段中，属于实际持久化存储。对象存储可作为后续替换实现；当前返回的是受服务端权限校验的 API 地址，不是公开静态链接。`hr:contract:read` 和员工可见范围共同控制合同列表及下载；上传额外要求 `hr:write`。
