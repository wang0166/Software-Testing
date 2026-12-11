ALTER TABLE hr_contract_files
  ALTER COLUMN archive_status TYPE VARCHAR(32),
  ADD COLUMN reviewed_by BIGINT REFERENCES users(id),
  ADD COLUMN reviewed_at TIMESTAMPTZ,
  ADD COLUMN review_note VARCHAR(1000),
  ADD COLUMN version BIGINT NOT NULL DEFAULT 0 CHECK (version >= 0);

ALTER TABLE hr_contract_files DROP CONSTRAINT IF EXISTS chk_hr_contract_file_status;
ALTER TABLE hr_contract_files ADD CONSTRAINT chk_hr_contract_file_status
  CHECK (archive_status IN ('PENDING', 'ARCHIVED', 'SUPPLEMENT_REQUIRED'));
-- Historical files were previously marked archived at upload. Keep them available,
-- and record their legacy status without attributing a fictional reviewer.
ALTER TABLE hr_contract_files ADD CONSTRAINT chk_hr_contract_review_metadata CHECK (
  (archive_status = 'PENDING' AND reviewed_by IS NULL AND reviewed_at IS NULL AND review_note IS NULL)
  OR (archive_status = 'ARCHIVED' AND (reviewed_by IS NULL AND reviewed_at IS NULL
      OR reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL))
  OR (archive_status = 'SUPPLEMENT_REQUIRED' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL
      AND review_note IS NOT NULL AND btrim(review_note) <> '')
);

ALTER TABLE hr_employee_profiles DROP CONSTRAINT chk_hr_contract_archive_status;
ALTER TABLE hr_employee_profiles ALTER COLUMN contract_archive_status TYPE VARCHAR(32);
ALTER TABLE hr_employee_profiles ADD CONSTRAINT chk_hr_contract_archive_status
  CHECK (contract_archive_status IN ('MISSING', 'PENDING', 'ARCHIVED', 'SUPPLEMENT_REQUIRED'));

UPDATE hr_employee_profiles p SET contract_archive_status = COALESCE(
  (SELECT f.archive_status FROM hr_contract_files f WHERE f.employee_id=p.user_id
   ORDER BY f.uploaded_at DESC,f.id DESC LIMIT 1), 'MISSING');

INSERT INTO permissions(code,name,module,description) VALUES
  ('hr:contract:review','劳动合同材料审核','hr','审核、归档或退回员工合同材料'),
  ('hr:all:read','全范围员工档案查看','hr','管理端查看员工档案和合同审核范围')
ON CONFLICT (code) DO NOTHING;
INSERT INTO role_permissions(role_code,permission_code) VALUES
  ('FOUNDER','hr:contract:review'),('ADMIN','hr:read'),
  ('ADMIN','hr:contract:read'),('ADMIN','hr:contract:review'),('ADMIN','hr:all:read')
ON CONFLICT DO NOTHING;
