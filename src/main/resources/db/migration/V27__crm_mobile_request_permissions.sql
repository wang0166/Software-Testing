-- Mobile CRM allows founders and department managers to request pass renewal.
-- The request itself does not change the pass; approval remains a separate action.
-- Mobile submits an empty targetId when requesting a new benefit configuration.
ALTER TABLE crm_service_requests DROP CONSTRAINT chk_crm_service_request_target;
ALTER TABLE crm_service_requests ADD CONSTRAINT chk_crm_service_request_target
    CHECK (type = 'BENEFIT_CONFIG' OR btrim(target_id) <> '');

ALTER TABLE crm_benefit_redemptions ADD COLUMN activity_title VARCHAR(200);

INSERT INTO permissions(code,name,module,description) VALUES
('crm:service:review','审核客户服务申请','crm','审核权益配置、核销纠错及年卡续期'),
('crm:offline-order:review','审核线下订单','crm','审核人工登记的线下业务单据')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_permissions (role_code, permission_code)
VALUES ('FOUNDER', 'crm:ticket:renew:request'),
       ('DEPT_MANAGER', 'crm:ticket:renew:request'),
       ('FOUNDER', 'crm:service:review'),
       ('FOUNDER', 'crm:offline-order:review')
ON CONFLICT DO NOTHING;
