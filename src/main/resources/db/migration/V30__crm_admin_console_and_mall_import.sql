-- V30: 管理端客户/商城/权益/审计接口所需的结构与权限
-- 只新增能力，不修改已发布迁移，不删除历史业务数据。

-- =====================================================
-- 1. 客户联系人
-- =====================================================

CREATE TABLE crm_customer_contacts (
    id BIGSERIAL PRIMARY KEY,

    customer_id BIGINT NOT NULL
        REFERENCES crm_customers(id) ON DELETE CASCADE,

    name VARCHAR(64) NOT NULL,

    position VARCHAR(64) NOT NULL DEFAULT '',

    phone VARCHAR(64),
    email VARCHAR(200),

    note VARCHAR(500) NOT NULL DEFAULT '',

    is_primary BOOLEAN NOT NULL DEFAULT false,

    status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_crm_contact_name
        CHECK (btrim(name) <> ''),

    CONSTRAINT chk_crm_contact_status
        CHECK (status IN ('ACTIVE', 'INACTIVE')),

    CONSTRAINT chk_crm_contact_primary_active
        CHECK (NOT is_primary OR status = 'ACTIVE')
);

CREATE INDEX idx_crm_contact_customer
    ON crm_customer_contacts(customer_id, id);

CREATE UNIQUE INDEX ux_crm_contact_primary
    ON crm_customer_contacts(customer_id)
    WHERE is_primary;

COMMENT ON TABLE crm_customer_contacts IS
    '客户联系人，停用记录保留历史；主要联系人最多一位且必须有效';

COMMENT ON COLUMN crm_customer_contacts.phone IS
    '联系人电话，客户标记敏感且无授权时响应中省略';


-- =====================================================
-- 2. 客户负责人分工（首位为主负责人）
-- =====================================================

CREATE TABLE crm_customer_owners (
    customer_id BIGINT NOT NULL
        REFERENCES crm_customers(id) ON DELETE CASCADE,

    employee_id BIGINT NOT NULL
        REFERENCES users(id) ON DELETE RESTRICT,

    sort_order INTEGER NOT NULL
        CHECK (sort_order >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (customer_id, employee_id)
);

CREATE UNIQUE INDEX ux_crm_customer_owner_order
    ON crm_customer_owners(customer_id, sort_order);

INSERT INTO crm_customer_owners(customer_id, employee_id, sort_order)
SELECT id, owner_id, 0 FROM crm_customers
ON CONFLICT DO NOTHING;

COMMENT ON TABLE crm_customer_owners IS
    '客户负责人分工，sort_order=0 与 crm_customers.owner_id 保持一致';


-- =====================================================
-- 3. 客户档案补充字段
-- =====================================================

ALTER TABLE crm_customers
    ADD COLUMN business_credit_code VARCHAR(64);

CREATE INDEX idx_crm_customer_credit_code
    ON crm_customers(upper(btrim(business_credit_code)))
    WHERE business_credit_code IS NOT NULL;

COMMENT ON COLUMN crm_customers.business_credit_code IS
    '统一社会信用代码，仅用于工商信息核对，不作为登录凭据';


-- =====================================================
-- 4. 会员权益版本与跟进字段
-- =====================================================

ALTER TABLE crm_benefits
    ADD COLUMN version BIGINT NOT NULL DEFAULT 0
        CHECK (version >= 0);

COMMENT ON COLUMN crm_benefits.version IS
    '权益乐观锁版本，配置修改、核销与纠错都会递增';

ALTER TABLE crm_activities
    ADD COLUMN next_plan VARCHAR(500) NOT NULL DEFAULT '',
    ADD COLUMN next_follow_up_date DATE;

-- 跟进沟通内容比业务记录更长，单独放宽备注长度。
ALTER TABLE crm_activities ALTER COLUMN note TYPE VARCHAR(2000);

ALTER TABLE crm_activities DROP CONSTRAINT chk_crm_activity_kind;
ALTER TABLE crm_activities ADD CONSTRAINT chk_crm_activity_kind
    CHECK (kind IN ('MALL', 'PERFORMANCE', 'BANQUET', 'VISIT', 'SALON', 'SERVICE', 'OTHER', 'FOLLOW_UP'));

CREATE INDEX idx_crm_activity_followup_plan
    ON crm_activities(next_follow_up_date)
    WHERE kind = 'FOLLOW_UP';

COMMENT ON COLUMN crm_activities.next_follow_up_date IS
    '下次跟进日期，仅 FOLLOW_UP 记录使用';


-- =====================================================
-- 5. 商城订单归属与导入追溯
-- =====================================================

-- 模板未提供可信会员编号时，订单允许只保存经管理员确认的客户归属。
ALTER TABLE crm_mall_orders
    ALTER COLUMN member_id DROP NOT NULL;

ALTER TABLE crm_mall_orders
    ADD COLUMN customer_id BIGINT
        REFERENCES crm_customers(id) ON DELETE RESTRICT,
    ADD COLUMN paid_at TIMESTAMPTZ,
    ADD COLUMN import_batch_id BIGINT
        REFERENCES crm_mall_import_batches(id) ON DELETE SET NULL;

CREATE INDEX idx_crm_mall_orders_customer
    ON crm_mall_orders(customer_id, ordered_at DESC);

CREATE INDEX idx_crm_mall_orders_batch
    ON crm_mall_orders(import_batch_id);

COMMENT ON COLUMN crm_mall_orders.customer_id IS
    '经确认的订单客户归属；单笔订单归属不等于会员绑定';

COMMENT ON COLUMN crm_mall_orders.paid_at IS
    '实际支付时间，未知时保留 NULL';


-- =====================================================
-- 6. 导入批次统计快照与行匹配信息
-- =====================================================

ALTER TABLE crm_mall_import_batches
    ADD COLUMN total_count INTEGER NOT NULL DEFAULT 0
        CHECK (total_count >= 0),
    ADD COLUMN ready_count INTEGER NOT NULL DEFAULT 0
        CHECK (ready_count >= 0),
    ADD COLUMN duplicate_count INTEGER NOT NULL DEFAULT 0
        CHECK (duplicate_count >= 0),
    ADD COLUMN invalid_count INTEGER NOT NULL DEFAULT 0
        CHECK (invalid_count >= 0),
    ADD COLUMN unmatched_count INTEGER NOT NULL DEFAULT 0
        CHECK (unmatched_count >= 0),
    ADD COLUMN imported_count INTEGER NOT NULL DEFAULT 0
        CHECK (imported_count >= 0);

ALTER TABLE crm_mall_import_rows
    ADD COLUMN match_type VARCHAR(32) NOT NULL DEFAULT 'NONE',
    ADD COLUMN match_reasons JSONB NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE crm_mall_import_rows
    ADD CONSTRAINT chk_mall_import_row_match_type
        CHECK (match_type IN ('VERIFIED_MEMBER', 'MANUAL', 'CANDIDATE', 'NONE')),
    ADD CONSTRAINT chk_mall_import_row_match_reasons
        CHECK (jsonb_typeof(match_reasons) = 'array');

-- 允许已确认客户归属、但缺少可信会员编号的行进入 READY。
ALTER TABLE crm_mall_import_rows DROP CONSTRAINT chk_mall_import_ready_row;
ALTER TABLE crm_mall_import_rows ADD CONSTRAINT chk_mall_import_ready_row
    CHECK (
        status <> 'READY'
        OR (
            customer_id IS NOT NULL
            AND order_number IS NOT NULL
            AND btrim(order_number) <> ''
            AND validation_errors = '[]'::jsonb
        )
    );

COMMENT ON COLUMN crm_mall_import_rows.match_type IS
    'VERIFIED_MEMBER 已核验会员、MANUAL 人工确认、CANDIDATE 仅推荐、NONE 无匹配';


-- =====================================================
-- 7. 管理端所需权限
-- =====================================================

INSERT INTO permissions(code, name, module, description) VALUES
  ('crm:all:read', '客户全公司范围查看', 'crm', '查看本公司全部客户，不受部门或负责人限制'),
  ('crm:benefit:write', '会员权益维护', 'crm', '新增和调整客户会员权益及履约状态'),
  ('crm:contact:write', '客户联系人维护', 'crm', '维护客户联系人及主要联系人'),
  ('crm:mall:read', '商城会员与订单查看', 'crm', '查看授权范围内的商城会员及订单'),
  ('crm:mall-import:write', '商城订单导入', 'crm', '上传、预览、关联并提交商城订单导入批次')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_permissions(role_code, permission_code) VALUES
  ('ADMIN', 'crm:read'),
  ('ADMIN', 'crm:write'),
  ('ADMIN', 'crm:all:read'),
  ('ADMIN', 'crm:owner:assign'),
  ('ADMIN', 'crm:link:write'),
  ('ADMIN', 'crm:contact:write'),
  ('ADMIN', 'crm:order:read'),
  ('ADMIN', 'crm:benefit:write'),
  ('ADMIN', 'crm:audit:read'),
  ('ADMIN', 'crm:revenue:read'),
  ('ADMIN', 'crm:activity:write'),
  ('ADMIN', 'crm:followup:write'),
  ('ADMIN', 'crm:mall:read'),
  ('ADMIN', 'crm:mall-import:write'),
  ('FOUNDER', 'crm:all:read'),
  ('FOUNDER', 'crm:benefit:write'),
  ('FOUNDER', 'crm:contact:write'),
  ('FOUNDER', 'crm:mall:read'),
  ('FOUNDER', 'crm:mall-import:write'),
  ('DEPT_MANAGER', 'crm:contact:write'),
  ('DEPT_MANAGER', 'crm:benefit:write'),
  ('DEPT_MANAGER', 'crm:mall:read')
ON CONFLICT DO NOTHING;

-- =====================================================
-- 8. 兼容性说明
-- =====================================================

-- 保留既有角色授权，不修改历史迁移。
-- 普通员工仍未获得管理端所需的客户、商城和导入权限。
-- 订单客户归属与会员绑定仍然分开维护，不互相推断。
