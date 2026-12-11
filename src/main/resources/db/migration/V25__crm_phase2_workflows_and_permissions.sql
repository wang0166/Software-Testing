-- V25: CRM 二期业务流程及个人授权基础结构
-- 保留历史业务数据，不修改已发布的迁移文件

-- =====================================================
-- 1. 线下订单登记与审核
-- =====================================================

CREATE TABLE crm_offline_orders (
    id BIGSERIAL PRIMARY KEY,

    customer_id BIGINT NOT NULL
        REFERENCES crm_customers(id),

    reference_no VARCHAR(100) NOT NULL,
    summary VARCHAR(500) NOT NULL,
    order_date DATE NOT NULL,

    amount_fen BIGINT NOT NULL
        CHECK (amount_fen >= 0),

    note TEXT NOT NULL DEFAULT '',

    status VARCHAR(32) NOT NULL DEFAULT 'PENDING',

    operator_id BIGINT NOT NULL
        REFERENCES users(id),

    reviewer_id BIGINT
        REFERENCES users(id),

    reviewed_at TIMESTAMPTZ,
    review_note TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_crm_offline_order_status
        CHECK (status IN (
            'PENDING',
            'APPROVED',
            'REJECTED',
            'COMPLETED',
            'CANCELLED'
        )),

    CONSTRAINT chk_crm_offline_order_reference
        CHECK (btrim(reference_no) <> ''),

    CONSTRAINT chk_crm_offline_order_summary
        CHECK (btrim(summary) <> '')
);

CREATE INDEX idx_crm_offline_orders_customer
    ON crm_offline_orders(customer_id, created_at DESC);

CREATE INDEX idx_crm_offline_orders_pending
    ON crm_offline_orders(created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_crm_offline_orders_operator
    ON crm_offline_orders(operator_id);

COMMENT ON TABLE crm_offline_orders IS
    '人工登记的线下订单及审核记录，不代表已付款商城订单';

COMMENT ON COLUMN crm_offline_orders.amount_fen IS
    '订单金额，单位为分';


-- =====================================================
-- 2. 统一客户服务申请
-- =====================================================

CREATE TABLE crm_service_requests (
    id BIGSERIAL PRIMARY KEY,

    customer_id BIGINT NOT NULL
        REFERENCES crm_customers(id),

    type VARCHAR(32) NOT NULL,

    target_id VARCHAR(100) NOT NULL,

    reason TEXT NOT NULL,

    status VARCHAR(32) NOT NULL DEFAULT 'PENDING',

    operator_id BIGINT NOT NULL
        REFERENCES users(id),

    source VARCHAR(32) NOT NULL DEFAULT 'MOBILE',

    reviewer_id BIGINT
        REFERENCES users(id),

    reviewed_at TIMESTAMPTZ,
    review_note TEXT,

    completed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_crm_service_request_type
        CHECK (type IN (
            'BENEFIT_CONFIG',
            'REDEMPTION_REVERSAL',
            'TICKET_RENEWAL'
        )),

    CONSTRAINT chk_crm_service_request_status
        CHECK (status IN (
            'PENDING',
            'APPROVED',
            'REJECTED',
            'COMPLETED',
            'CANCELLED'
        )),

    CONSTRAINT chk_crm_service_request_target
        CHECK (btrim(target_id) <> ''),

    CONSTRAINT chk_crm_service_request_reason
        CHECK (btrim(reason) <> '')
);

CREATE INDEX idx_crm_service_requests_customer
    ON crm_service_requests(customer_id, created_at DESC);

CREATE INDEX idx_crm_service_requests_pending
    ON crm_service_requests(created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_crm_service_requests_operator
    ON crm_service_requests(operator_id);

CREATE UNIQUE INDEX uq_crm_service_requests_pending
    ON crm_service_requests(customer_id, type, target_id)
    WHERE status = 'PENDING';

COMMENT ON TABLE crm_service_requests IS
    '权益补发、核销纠错及演出年卡续期统一服务申请';


-- =====================================================
-- 3. 员工个人额外授权
-- =====================================================

CREATE TABLE user_permissions (
    user_id BIGINT NOT NULL
        REFERENCES users(id) ON DELETE CASCADE,

    permission_code VARCHAR(64) NOT NULL
        REFERENCES permissions(code) ON DELETE CASCADE,

    granted_by BIGINT
        REFERENCES users(id),

    granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (user_id, permission_code)
);

CREATE INDEX idx_user_permissions_code
    ON user_permissions(permission_code);

COMMENT ON TABLE user_permissions IS
    '员工个人额外授权，与角色默认权限分别管理';


-- =====================================================
-- 4. CRM 客户会员信息扩展
-- =====================================================

ALTER TABLE crm_customers
    ADD COLUMN member_status VARCHAR(32),
    ADD COLUMN member_joined_at DATE;

COMMENT ON COLUMN crm_customers.member_status IS
    '会员状态，历史未知数据暂时保留NULL';

COMMENT ON COLUMN crm_customers.member_joined_at IS
    '实际入会日期，不使用客户档案创建时间代替';


-- =====================================================
-- 5. CRM 操作审计扩展
-- =====================================================

ALTER TABLE operation_audits
    ADD COLUMN customer_id BIGINT,
    ADD COLUMN source VARCHAR(32),
    ADD COLUMN before_data JSONB,
    ADD COLUMN after_data JSONB;

CREATE INDEX idx_operation_audits_customer
    ON operation_audits(customer_id, created_at DESC)
    WHERE customer_id IS NOT NULL;

COMMENT ON COLUMN operation_audits.customer_id IS
    'CRM 操作所属客户编号';

COMMENT ON COLUMN operation_audits.before_data IS
    '经过敏感信息处理的修改前数据';

COMMENT ON COLUMN operation_audits.after_data IS
    '经过敏感信息处理的修改后数据';
-- =====================================================
-- 6. CRM 二期细粒度权限定义
-- =====================================================

INSERT INTO permissions (code, name, module, description)
VALUES
(
    'crm:customer:create',
    '新增客户档案',
    'crm',
    '创建CRM客户基础档案'
),
(
    'crm:customer:write',
    '编辑客户资料',
    'crm',
    '维护授权范围内的客户资料'
),
(
    'crm:membership:write',
    '修改会员等级',
    'crm',
    '维护客户会员等级及相关会员信息'
),
(
    'crm:link:write',
    '客户业务关联',
    'crm',
    '关联商城会员及演出年卡'
),
(
    'crm:owner:assign',
    '分配客户负责人',
    'crm',
    '调整授权范围内的客户负责人'
),
(
    'crm:order:read',
    '查看商城订单',
    'crm',
    '查询客户关联的商城订单'
),
(
    'crm:offline-order:read',
    '查看线下订单',
    'crm',
    '查询客户人工登记的线下订单'
),
(
    'crm:offline-order:write',
    '登记线下订单',
    'crm',
    '新增或修改符合条件的待审核线下订单'
),
(
    'crm:benefit:redeem',
    '会员权益核销',
    'crm',
    '核销授权客户的可用会员权益'
),
(
    'crm:benefit:config:request',
    '申请权益补发',
    'crm',
    '提交会员权益配置或补发申请'
),
(
    'crm:benefit:correction:request',
    '申请核销纠错',
    'crm',
    '提交权益核销纠错申请'
),
(
    'crm:ticket:renew:request',
    '申请年卡续期',
    'crm',
    '提交演出年卡续期申请'
),
(
    'crm:followup:write',
    '新增客户跟进',
    'crm',
    '记录授权客户的业务跟进信息'
),
(
    'crm:activity:write',
    '新增业务记录',
    'crm',
    '维护授权客户的业务参与记录'
),
(
    'crm:audit:read',
    '查看客户修改历史',
    'crm',
    '查询授权范围内的客户操作审计记录'
),
(
    'hr:contract:file:read',
    '查看合同原件',
    'hr',
    '查看授权范围内的员工合同文件'
)
ON CONFLICT (code) DO NOTHING;


-- =====================================================
-- 7. CRM 二期角色默认权限
-- =====================================================

-- 创始人：全部已确认的CRM操作权限

INSERT INTO role_permissions (role_code, permission_code)
VALUES
('FOUNDER', 'crm:customer:create'),
('FOUNDER', 'crm:customer:write'),
('FOUNDER', 'crm:membership:write'),
('FOUNDER', 'crm:link:write'),
('FOUNDER', 'crm:owner:assign'),
('FOUNDER', 'crm:order:read'),
('FOUNDER', 'crm:offline-order:read'),
('FOUNDER', 'crm:offline-order:write'),
('FOUNDER', 'crm:benefit:redeem'),
('FOUNDER', 'crm:benefit:config:request'),
('FOUNDER', 'crm:benefit:correction:request'),
('FOUNDER', 'crm:followup:write'),
('FOUNDER', 'crm:activity:write'),
('FOUNDER', 'crm:audit:read'),
('FOUNDER', 'hr:contract:file:read')
ON CONFLICT DO NOTHING;


-- 部门经理：本部门客户业务管理

INSERT INTO role_permissions (role_code, permission_code)
VALUES
('DEPT_MANAGER', 'crm:customer:create'),
('DEPT_MANAGER', 'crm:customer:write'),
('DEPT_MANAGER', 'crm:link:write'),
('DEPT_MANAGER', 'crm:owner:assign'),
('DEPT_MANAGER', 'crm:order:read'),
('DEPT_MANAGER', 'crm:offline-order:read'),
('DEPT_MANAGER', 'crm:offline-order:write'),
('DEPT_MANAGER', 'crm:benefit:redeem'),
('DEPT_MANAGER', 'crm:benefit:config:request'),
('DEPT_MANAGER', 'crm:benefit:correction:request'),
('DEPT_MANAGER', 'crm:followup:write'),
('DEPT_MANAGER', 'crm:activity:write'),
('DEPT_MANAGER', 'crm:audit:read')
ON CONFLICT DO NOTHING;


-- 组长：本小组日常CRM业务处理

INSERT INTO role_permissions (role_code, permission_code)
VALUES
('TEAM_LEADER', 'crm:benefit:redeem'),
('TEAM_LEADER', 'crm:benefit:correction:request'),
('TEAM_LEADER', 'crm:followup:write'),
('TEAM_LEADER', 'crm:activity:write')
ON CONFLICT DO NOTHING;


-- 普通员工：授权客户日常业务处理

INSERT INTO role_permissions (role_code, permission_code)
VALUES
('EMPLOYEE', 'crm:benefit:redeem'),
('EMPLOYEE', 'crm:benefit:correction:request'),
('EMPLOYEE', 'crm:followup:write'),
('EMPLOYEE', 'crm:activity:write')
ON CONFLICT DO NOTHING;


-- =====================================================
-- 8. 兼容性说明
-- =====================================================

-- 保留原有 crm:read、crm:write 等权限。
-- 后端完成独立权限校验后，再评估旧权限的废弃方案。
-- 不自动为 ADMIN 分配新增业务权限。
-- 不自动为任何员工添加个人额外授权。
-- 年卡续期申请的默认岗位权限待业务规则确认。
-- 审批权限待管理端和后端统一规则后补充。