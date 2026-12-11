-- V26: CRM mall import and review integrity
-- Preserve all existing V24/V25 business data.

-- =====================================================
-- 1. Mall member information
-- =====================================================

ALTER TABLE crm_mall_members
    ADD COLUMN user_name VARCHAR(200),
    ADD COLUMN member_expires_on DATE,
    ADD COLUMN member_note TEXT,
    ADD COLUMN saved_amount_fen BIGINT
        CHECK (saved_amount_fen >= 0),
    ADD COLUMN activity_count INTEGER
        CHECK (activity_count >= 0),
    ADD COLUMN non_winning_count INTEGER
        CHECK (non_winning_count >= 0),
    ADD COLUMN created_at TIMESTAMPTZ
        NOT NULL DEFAULT now(),
    ADD COLUMN updated_at TIMESTAMPTZ
        NOT NULL DEFAULT now();

COMMENT ON COLUMN crm_mall_members.user_name IS
    '商城用户名称，不作为会员唯一身份标识';

COMMENT ON COLUMN crm_mall_members.saved_amount_fen IS
    '会员权益累计已省金额，单位为分';


-- =====================================================
-- 2. Mall order payment and logistics information
-- =====================================================

ALTER TABLE crm_mall_orders
    ADD COLUMN transaction_number VARCHAR(100),
    ADD COLUMN paid_amount_fen BIGINT
        CHECK (paid_amount_fen >= 0),
    ADD COLUMN payment_status VARCHAR(32),
    ADD COLUMN recipient_name VARCHAR(200),
    ADD COLUMN recipient_phone VARCHAR(64),
    ADD COLUMN recipient_address TEXT,
    ADD COLUMN courier_company VARCHAR(100),
    ADD COLUMN tracking_number VARCHAR(100),
    ADD COLUMN created_at TIMESTAMPTZ
        NOT NULL DEFAULT now(),
    ADD COLUMN updated_at TIMESTAMPTZ
        NOT NULL DEFAULT now();

CREATE INDEX idx_crm_mall_orders_transaction
    ON crm_mall_orders(transaction_number)
    WHERE transaction_number IS NOT NULL;

CREATE INDEX idx_crm_mall_orders_status
    ON crm_mall_orders(status, ordered_at DESC);

COMMENT ON COLUMN crm_mall_orders.paid_amount_fen IS
    '实付金额，单位为分；NULL表示尚未获得真实支付数据';

COMMENT ON COLUMN crm_mall_orders.recipient_phone IS
    '收货联系电话，不直接作为CRM客户身份依据';


-- =====================================================
-- 3. Mall import batches
-- =====================================================

CREATE TABLE crm_mall_import_batches (
    id BIGSERIAL PRIMARY KEY,

    batch_no VARCHAR(100) NOT NULL UNIQUE,

    file_name VARCHAR(255) NOT NULL,

    file_sha256 VARCHAR(64),

    status VARCHAR(32) NOT NULL DEFAULT 'PREVIEW',

    version BIGINT NOT NULL DEFAULT 0
        CHECK (version >= 0),

    operator_id BIGINT NOT NULL
        REFERENCES users(id),

    committed_by BIGINT
        REFERENCES users(id),

    committed_at TIMESTAMPTZ,

    error_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_mall_import_batch_status
        CHECK (status IN (
            'PREVIEW',
            'COMMITTED',
            'CANCELLED',
            'FAILED'
        )),

    CONSTRAINT chk_mall_import_batch_number
        CHECK (btrim(batch_no) <> ''),

    CONSTRAINT chk_mall_import_file_name
        CHECK (btrim(file_name) <> ''),

    CONSTRAINT chk_mall_import_file_sha256
        CHECK (
            file_sha256 IS NULL
            OR file_sha256 ~ '^[0-9a-fA-F]{64}$'
        ),

    CONSTRAINT chk_mall_import_commit_metadata
        CHECK (
            status <> 'COMMITTED'
            OR (
                committed_by IS NOT NULL
                AND committed_at IS NOT NULL
            )
        )
);

CREATE INDEX idx_crm_mall_import_batches_created
    ON crm_mall_import_batches(created_at DESC);

CREATE INDEX idx_crm_mall_import_batches_operator
    ON crm_mall_import_batches(operator_id);

CREATE INDEX idx_crm_mall_import_batches_sha256
    ON crm_mall_import_batches(file_sha256);

COMMENT ON TABLE crm_mall_import_batches IS
    '商城Excel导入批次及提交历史';


-- =====================================================
-- 4. Mall import preview rows
-- =====================================================

CREATE TABLE crm_mall_import_rows (
    id BIGSERIAL PRIMARY KEY,

    batch_id BIGINT NOT NULL
        REFERENCES crm_mall_import_batches(id),

    source_row_number INTEGER NOT NULL
        CHECK (source_row_number > 0),

    raw_data JSONB NOT NULL,

    parsed_data JSONB NOT NULL DEFAULT '{}'::jsonb,

    order_number VARCHAR(100),

    transaction_number VARCHAR(100),

    customer_id BIGINT
        REFERENCES crm_customers(id),

    member_id VARCHAR(100),

    status VARCHAR(32) NOT NULL DEFAULT 'UNMATCHED',

    validation_errors JSONB NOT NULL DEFAULT '[]'::jsonb,

    imported_order_id BIGINT
        REFERENCES crm_mall_orders(id),

    matched_by BIGINT
        REFERENCES users(id),

    matched_at TIMESTAMPTZ,

    version BIGINT NOT NULL DEFAULT 0
        CHECK (version >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT uq_mall_import_source_row
        UNIQUE (batch_id, source_row_number),

    CONSTRAINT chk_mall_import_row_status
        CHECK (status IN (
            'READY',
            'UNMATCHED',
            'DUPLICATE',
            'INVALID',
            'IMPORTED',
            'SKIPPED'
        )),

    CONSTRAINT chk_mall_import_raw_data
        CHECK (jsonb_typeof(raw_data) = 'object'),

    CONSTRAINT chk_mall_import_parsed_data
        CHECK (jsonb_typeof(parsed_data) = 'object'),

    CONSTRAINT chk_mall_import_validation_errors
        CHECK (jsonb_typeof(validation_errors) = 'array'),

    CONSTRAINT chk_mall_import_ready_row
        CHECK (
            status <> 'READY'
            OR (
                customer_id IS NOT NULL
                AND member_id IS NOT NULL
                AND btrim(member_id) <> ''
                AND order_number IS NOT NULL
                AND btrim(order_number) <> ''
                AND validation_errors = '[]'::jsonb
            )
        ),

    CONSTRAINT chk_mall_import_imported_row
        CHECK (
            status <> 'IMPORTED'
            OR imported_order_id IS NOT NULL
        )
);

CREATE INDEX idx_crm_mall_import_rows_status
    ON crm_mall_import_rows(batch_id, status);

CREATE INDEX idx_crm_mall_import_rows_order
    ON crm_mall_import_rows(order_number);

CREATE INDEX idx_crm_mall_import_rows_customer
    ON crm_mall_import_rows(customer_id);

CREATE UNIQUE INDEX uq_crm_mall_import_rows_imported_order
    ON crm_mall_import_rows(imported_order_id)
    WHERE imported_order_id IS NOT NULL;

COMMENT ON TABLE crm_mall_import_rows IS
    '商城Excel预览、客户匹配、异常校验及正式导入追溯';

COMMENT ON COLUMN crm_mall_import_rows.raw_data IS
    'Excel原始字段，仅限获得授权的导入管理人员访问';

COMMENT ON COLUMN crm_mall_import_rows.parsed_data IS
    '标准化解析后的字段，正式提交前由后端重新校验';

COMMENT ON COLUMN crm_mall_import_rows.member_id IS
    '预览阶段的候选会员编号，允许正式提交时创建对应会员';


-- =====================================================
-- 5. Offline order review version
-- =====================================================

ALTER TABLE crm_offline_orders
    ADD COLUMN version BIGINT NOT NULL DEFAULT 0
        CHECK (version >= 0),
    ADD COLUMN evidence_object_key VARCHAR(500);

COMMENT ON COLUMN crm_offline_orders.version IS
    '乐观锁版本，由后端原子更新';

COMMENT ON COLUMN crm_offline_orders.evidence_object_key IS
    '审核凭证的受控存储对象标识，不保存公开下载地址';


-- =====================================================
-- 6. Service request review integrity
-- =====================================================

ALTER TABLE crm_service_requests
    ADD COLUMN version BIGINT NOT NULL DEFAULT 0
        CHECK (version >= 0),
    ADD COLUMN request_data JSONB
        NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN result_data JSONB,
    ADD COLUMN evidence_object_key VARCHAR(500),

    ADD CONSTRAINT chk_crm_request_data_object
        CHECK (jsonb_typeof(request_data) = 'object'),

    ADD CONSTRAINT chk_crm_result_data_object
        CHECK (
            result_data IS NULL
            OR jsonb_typeof(result_data) = 'object'
        );

COMMENT ON COLUMN crm_service_requests.request_data IS
    '权益补发数量、年卡续期参数等结构化申请数据';

COMMENT ON COLUMN crm_service_requests.result_data IS
    '审核执行后的结构化结果';

COMMENT ON COLUMN crm_service_requests.version IS
    '审核乐观锁版本，由后端事务维护';


-- =====================================================
-- 7. Preserve reversed redemption history
-- =====================================================

ALTER TABLE crm_benefit_redemptions
    ADD COLUMN reversed_at TIMESTAMPTZ,

    ADD COLUMN reversed_by BIGINT
        REFERENCES users(id),

    ADD COLUMN reversal_reason TEXT,

    ADD COLUMN reversal_request_id BIGINT
        REFERENCES crm_service_requests(id),

    ADD CONSTRAINT chk_crm_redemption_reversal
        CHECK (
            (
                reversed_at IS NULL
                AND reversed_by IS NULL
                AND reversal_reason IS NULL
                AND reversal_request_id IS NULL
            )
            OR
            (
                reversed_at IS NOT NULL
                AND reversed_by IS NOT NULL
                AND reversal_reason IS NOT NULL
                AND btrim(reversal_reason) <> ''
                AND reversal_request_id IS NOT NULL
                AND reversed_at >= redeemed_at
            )
        );

CREATE UNIQUE INDEX uq_crm_redemption_reversal_request
    ON crm_benefit_redemptions(reversal_request_id)
    WHERE reversal_request_id IS NOT NULL;

CREATE INDEX idx_crm_redemptions_active_benefit
    ON crm_benefit_redemptions(benefit_id)
    WHERE reversed_at IS NULL;

COMMENT ON COLUMN crm_benefit_redemptions.reversed_at IS
    '核销撤销时间；NULL表示该核销尚未撤销';


-- =====================================================
-- 8. Compatibility notes
-- =====================================================

-- Existing orders retain unknown payment information.
-- Do not infer paid amounts from order amounts.
-- Do not overwrite existing customer/member links.
-- Do not automatically import demonstration data.
-- Do not automatically grant new approval permissions.
-- The backend must implement transactional review,
-- authorization, version checks and import validation.