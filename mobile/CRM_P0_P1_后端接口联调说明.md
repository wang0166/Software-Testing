# Pandora CRM 移动端 P0 / P1 后端接口联调说明

本次移动端在已通过的 CRM 基础版本上增加联系人管理、客户查重、跟进提醒、客户筛选、跟进分页搜索，以及负责人主要/协作分工和变更记录展示。

**重要：** DemoCrmGateway 已实现可运行的内存演示逻辑；ApiCrmGateway 已接入下列接口约定，但这不代表当前服务端已经部署这些接口。生产环境不使用本地假数据。服务端未部署时，移动端会显示接口不可用，或对提醒/跟进列表/查重执行文档中注明的旧接口兼容回退。

## 1. 客户联系人（P0）

### GET `/crm/customers/{customerId}/contacts`

返回当前用户有权查看的联系人（包含停用联系人，历史记录不物理删除）。

```json
{
  "code": 0,
  "data": {
    "items": [
      {
        "id": "CT-1001",
        "customerId": "C-001",
        "name": "张某",
        "position": "采购负责人",
        "phone": "138****0000",
        "email": "zh***@example.com",
        "note": "主要沟通窗口",
        "status": "ACTIVE",
        "isPrimary": true
      }
    ]
  }
}
```

手机号、邮箱必须由服务端按权限脱敏；不要依赖客户端隐藏敏感信息。移动端还会按敏感信息权限再次做展示层脱敏，作为防御性措施，不替代服务端鉴权。无明文权限的用户编辑其他联系人字段时，移动端会省略掩码电话/邮箱字段。

### POST `/crm/customers/{customerId}/contacts`
### PUT `/crm/customers/{customerId}/contacts/{contactId}`

请求字段：`name`、`position`、`phone`、`email`、`note`、`isPrimary`、`status`。
没有敏感信息权限时，移动端在 `POST` 新建联系人时不发送电话/邮箱字段；在 `PUT` 更新时，如果当前用户无明文权限或拿到的是脱敏电话/邮箱，也会省略对应字段。后端必须将“字段缺省”解释为新建时空值、更新时保留原值；显式传空字符串才表示清空。这样员工编辑联系人姓名或职务时，不会把 `138****0000` 之类的掩码覆盖进真实号码。

服务端必须保证同一客户最多一位有效主要联系人；停用主要联系人时应原子地重新指定主要联系人或明确返回“暂无主要联系人”。需要记录创建、编辑、设为主要及停用审计。

权限建议：`CRM_CONTACT_READ`、`CRM_CONTACT_WRITE`；电话/邮箱明文返回还必须经过敏感信息权限校验。

## 2. 客户重复核验（P0）

### POST `/crm/customers/duplicate-check`

请求：

```json
{
  "name": "云杉科技",
  "phone": "13800138000",
  "businessCreditCode": "统一社会信用代码"
}
```

响应 `data.items` 为潜在重复客户，建议每项包含 `customer` 和 `matchedFields`。对调用人无权查看的客户，不应泄露客户名称、联系人或其他 PII；可以只返回“存在潜在重复”及可展示的非敏感匹配原因。

企业统一社会信用代码只对敏感信息授权用户显示和提交。无敏感权限用户编辑客户时，移动端会省略 `businessCreditCode` 字段；后端必须把缺省解释为保留原值。创建客户 `POST /crm/customers` 同时接收：
- `businessCreditCode`
- `duplicateCheckPhone`
- `duplicateOverrideReason`（仅用户核验后仍需建档时提供）

Demo 数据中的电话号码本身是脱敏样例，只按尾号提示“疑似重复”，不能当作精确匹配；生产环境必须在服务端安全地按完整规范化号码核验。服务端必须在创建事务中再次校验重复情况；若允许覆盖，必须记录覆盖原因和操作人。客户端查重只作提示，不能代替服务端唯一性/并发校验。

旧服务端未部署查重接口时，移动端只回退到已有客户搜索进行名称核验，并明确提示电话及统一社会信用代码查重尚未启用。

## 3. 跟进提醒（P0）

### GET `/crm/follow-ups/reminders?scope=authorized&days=3`

返回当前用户有权查看的、状态非已完成/已取消且存在下次跟进日期的记录。建议包含逾期记录及未来 3 天记录：

`activityId`、`customerId`、`customerName`、`title`、`dueDate`、`nextPlan`、`status`、`ownerName`。

日期按业务时区（建议 Asia/Shanghai）计算。移动端提醒页展示逾期、今日和未来 3 天记录；目前是应用内提醒列表，不等于系统推送通知。服务端必须按当前用户数据范围过滤，不可把其他部门客户的提醒返回给客户端。

旧接口兼容：若该接口返回 404，移动端会分页读取客户列表和现有客户活动接口，解析现有跟进 `note` 中的“下次日期/下次计划”生成提醒。该回退会增加请求数量，建议正式部署提醒接口。

## 4. 客户列表筛选（P1）

现有 `GET /crm/customers` 增加可选查询参数：
- `ownerId`：主要负责人或协作负责人命中均应返回。
- `memberStatus`：`ACTIVE` / `EXPIRED` / `INACTIVE` / `DISABLED`，仅筛选个人客户；企业客户不参与。普通客户（非会员）应归入 `INACTIVE`，不能因旧接口默认值被误标为有效会员。
- `followedWithinDays`：最近 N 天有客户跟进。
- `withoutFollowUp=true`：从未有 FOLLOW_UP 记录。

客户列表响应建议包含 `lastFollowUpAt`。筛选必须在服务端按用户权限范围执行，分页总数必须是筛选后的总数。

## 5. 负责人筛选和主要/协作负责人（P1）

### GET `/crm/owners?active=true`

返回当前登录用户在 CRM 授权范围内可用于客户列表筛选的在职负责人候选项：`id`、`label`、`detail`。

负责人分配页继续使用客户级候选接口：`GET /crm/customers/{customerId}/candidates?type=OWNER&keyword=&page=1&size=20`。该接口必须按客户部门/团队、员工在职状态和当前操作者权限过滤，不能仅返回全公司员工。

现有 `PUT /crm/customers/{customerId}/owner` 可同时接收 `ownerIds` 和可选 `handoverNote`（最多 200 字）；`handoverNote` 应写入负责人变更审计。`ownerIds` 顺序有业务含义：
- `ownerIds[0]` 为主要负责人；
- 其余 ID 为协作负责人；
- 响应必须返回有序 `ownerIds`、对应顺序的 `ownerNames`，并将兼容字段 `ownerId` / `ownerName` 设置为主要负责人。

每次负责人变更必须在服务端审计中保存旧负责人、新负责人、交接说明、操作人、时间及来源。建议审计 action 使用“分配负责人”或包含 `OWNER` 的动作码；移动端“负责人变更历史”从客户操作记录中筛选该类动作。

## 6. 跟进记录搜索和分页（P1）

### GET `/crm/customers/{customerId}/follow-ups?keyword=&page=1&size=20`

返回仅 `kind=FOLLOW_UP` 的记录，支持主题、日期、内容、记录人、状态编码及中文状态名称关键词搜索。响应应为分页对象：`items`、`total`。当前为兼容旧接口，跟进详情仍编码在 `note` 字段且受 200 字符限制；企业正式版建议将沟通内容、反馈、下次计划和下次日期迁移为独立字段，避免长记录被截断。

若新接口未部署，移动端会回退到现有 `/crm/customers/{customerId}/activities` 并遍历所有分页后在客户端过滤；正式环境应部署新接口，避免大客户活动量较大时请求过多。

## 7. 本轮暂缓的复杂功能

本轮不增加跟进图片/文件附件上传。附件上传需要文件选择、大小与格式校验、授权下载地址、服务端存储及病毒/内容安全策略，当前并非 CRM 日常跟进的必要闭环。后续如甲方明确需要，再接入统一文件服务，不在移动端模拟上传成功。

## 8. 审计和数据安全

- 所有新接口都必须重新校验登录身份、岗位权限、部门/团队/客户数据范围；客户端 `CrmAccess` 仅控制界面显示。
- 联系人电话、邮箱、企业统一社会信用代码属于敏感信息，服务端负责脱敏及字段级权限。
- 客户查重不得向无权限用户泄露其他部门客户的明文信息。
- 负责人调整、联系人变更、重复建档覆盖均需有审计记录。
- 跟进提醒必须按业务时区统一计算，避免设备时区不同造成逾期判断错误。
- DemoCrmGateway 数据仅存在 AppState 内存，不写入本地偏好设置，不可用于真实客户资料。

## 创始人授权与资料审批

服务端以创始人明确确认的负责人列表限制客户查询、营收、订单及跟进。部署 V31 后，创始人通过 `PUT /crm/customers/{id}/owner` 确认历史分工。管理员账号需要分配到客户才能为其提交商城订单。移动端的权益和订单只读。

员工向 `POST /crm/customers/{id}/change-requests` 提交 `name`、`business` 和 `remark`，成功返回申请 ID 与 `PENDING`。创始人通过 `GET /crm/change-requests?status=PENDING&page=1&size=20` 分页查询，并向 `POST /crm/change-requests/{id}/review` 提交 `decision`（`APPROVE` 或 `REJECT`）及可选 `reason`。已处理、或批准时原资料已变更，返回 409。

跟进提醒读取 CRM 跟进记录的下次沟通日期，以北京时间计算。每日事项使用独立数据，不写入跟进副本。商城订单和模板中的权益累计数据随同一批次提交。档案展示最近一笔导入订单（下单时间、订单 ID 降序）的权益快照，逐笔订单保留原值。
