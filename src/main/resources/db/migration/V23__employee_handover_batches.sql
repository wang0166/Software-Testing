CREATE TABLE employee_handover_batches (
  id BIGSERIAL PRIMARY KEY,
  original_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  recipient_id BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  initiated_by BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  status VARCHAR(16) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','COMPLETED')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  confirmed_at TIMESTAMPTZ,
  CHECK (original_user_id <> recipient_id)
);
CREATE UNIQUE INDEX ux_employee_handover_pending ON employee_handover_batches(original_user_id)
  WHERE status='PENDING';
CREATE TABLE employee_handover_items (
  batch_id BIGINT NOT NULL REFERENCES employee_handover_batches(id) ON DELETE RESTRICT,
  item_type VARCHAR(32) NOT NULL,
  item_id BIGINT NOT NULL,
  PRIMARY KEY(batch_id,item_type,item_id)
);
