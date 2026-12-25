-- 历史负责人缺少分配人凭据，保留原始分工，创始人重新确认后生效。
ALTER TABLE crm_customer_owners ADD COLUMN assigned_by BIGINT REFERENCES users(id);
UPDATE crm_customer_owners co SET assigned_by = a.operator_id
FROM operation_audits a JOIN users u ON u.id=a.operator_id AND u.role_code='FOUNDER'
WHERE a.customer_id=co.customer_id AND a.created_at=co.created_at
  AND a.action IN ('OWNER_ASSIGNED','CUSTOMER_CREATED','CUSTOMER_UPDATED')
  AND EXISTS (SELECT 1 FROM crm_customer_owners primary_owner
              JOIN crm_customers c ON c.id=primary_owner.customer_id AND c.owner_id=primary_owner.employee_id
              WHERE primary_owner.customer_id=co.customer_id AND primary_owner.sort_order=0);

CREATE INDEX idx_crm_explicit_owner ON crm_customer_owners(employee_id, customer_id)
    WHERE assigned_by IS NOT NULL;

CREATE TABLE crm_customer_change_requests (
    id BIGSERIAL PRIMARY KEY,
    customer_id BIGINT NOT NULL REFERENCES crm_customers(id),
    applicant_id BIGINT NOT NULL REFERENCES users(id),
    name VARCHAR(200) NOT NULL,
    business VARCHAR(64) NOT NULL,
    remark TEXT NOT NULL,
    base_updated_at TIMESTAMPTZ NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
    reviewer_id BIGINT REFERENCES users(id),
    review_note VARCHAR(200),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    reviewed_at TIMESTAMPTZ
);
CREATE INDEX idx_crm_change_status ON crm_customer_change_requests(status, id);

DELETE FROM role_permissions WHERE role_code <> 'FOUNDER'
    AND permission_code IN ('crm:all:read','crm:owner:assign');
INSERT INTO role_permissions(role_code,permission_code) VALUES
    ('ADMIN','crm:benefit:redeem'),('ADMIN','crm:service:review')
ON CONFLICT DO NOTHING;

ALTER TABLE crm_mall_orders
    ADD COLUMN user_name TEXT,
    ADD COLUMN member_note TEXT,
    ADD COLUMN member_expires_on DATE,
    ADD COLUMN saved_amount_fen BIGINT CHECK (saved_amount_fen >= 0),
    ADD COLUMN activity_count INTEGER CHECK (activity_count >= 0),
    ADD COLUMN non_winning_count INTEGER CHECK (non_winning_count >= 0);
ALTER TABLE crm_mall_import_rows DROP CONSTRAINT chk_mall_import_row_match_type;
ALTER TABLE crm_mall_import_rows ADD CONSTRAINT chk_mall_import_row_match_type
    CHECK (match_type IN ('NONE','MANUAL','VERIFIED_MEMBER','CANDIDATE','MEMBER_NOTE'));

-- 兼容旧移动端只写入五行跟进备注的记录，跳过无效日期。
DO $$
DECLARE
    item RECORD;
BEGIN
    FOR item IN
        SELECT id, split_part(replace(note, chr(13), ''), chr(10), 4) AS plan_line,
               split_part(replace(note, chr(13), ''), chr(10), 5) AS date_line
        FROM crm_activities
        WHERE kind='FOLLOW_UP' AND next_follow_up_date IS NULL
          AND note LIKE '跟进方式：%下次计划：%下次日期：%'
    LOOP
        IF item.date_line ~ '^下次日期：[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND item.plan_line LIKE '下次计划：%' THEN
            BEGIN
                UPDATE crm_activities SET next_follow_up_date=substr(item.date_line,6)::date,
                    next_plan=COALESCE(NULLIF(next_plan,''),left(substr(item.plan_line,6),500))
                WHERE id=item.id;
            EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN CONTINUE;
            END;
        END IF;
    END LOOP;
END $$;
