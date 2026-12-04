-- Source records are populated by the mall/ticket integration, never inferred from customer input.
CREATE TABLE crm_mall_members (
  member_id VARCHAR(100) PRIMARY KEY
);
CREATE TABLE crm_mall_orders (
  id BIGSERIAL PRIMARY KEY,
  member_id VARCHAR(100) NOT NULL REFERENCES crm_mall_members(member_id),
  order_number VARCHAR(100) NOT NULL UNIQUE,
  product_summary VARCHAR(500) NOT NULL,
  amount_fen BIGINT NOT NULL CHECK (amount_fen >= 0),
  ordered_at TIMESTAMPTZ NOT NULL,
  status VARCHAR(32) NOT NULL
);
CREATE INDEX idx_crm_mall_orders_member ON crm_mall_orders(member_id, ordered_at DESC);

CREATE TABLE crm_ticket_passes (
  card_id VARCHAR(100) PRIMARY KEY,
  tier VARCHAR(64) NOT NULL,
  valid_from DATE NOT NULL,
  valid_until DATE NOT NULL,
  total_count INTEGER NOT NULL CHECK (total_count >= 0),
  used_count INTEGER NOT NULL DEFAULT 0 CHECK (used_count >= 0 AND used_count <= total_count),
  CHECK (valid_until >= valid_from)
);
CREATE TABLE crm_ticket_pass_uses (
  id BIGSERIAL PRIMARY KEY,
  card_id VARCHAR(100) NOT NULL REFERENCES crm_ticket_passes(card_id),
  activity_id BIGINT REFERENCES crm_activities(id),
  event_name VARCHAR(200) NOT NULL,
  used_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  redemption_id BIGINT UNIQUE
);
CREATE INDEX idx_crm_ticket_pass_uses_card ON crm_ticket_pass_uses(card_id, used_at DESC);

CREATE TABLE crm_benefit_redemptions (
  id BIGSERIAL PRIMARY KEY,
  benefit_id BIGINT NOT NULL REFERENCES crm_benefits(id),
  customer_id BIGINT NOT NULL REFERENCES crm_customers(id),
  operator_id BIGINT NOT NULL REFERENCES users(id),
  activity_id BIGINT REFERENCES crm_activities(id),
  note VARCHAR(1000) NOT NULL DEFAULT '',
  redeemed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_crm_redemptions_customer ON crm_benefit_redemptions(customer_id, redeemed_at DESC);
ALTER TABLE crm_ticket_pass_uses ADD CONSTRAINT fk_ticket_use_redemption
  FOREIGN KEY (redemption_id) REFERENCES crm_benefit_redemptions(id);

CREATE TABLE hr_contract_files (
  id BIGSERIAL PRIMARY KEY,
  employee_id BIGINT NOT NULL REFERENCES users(id),
  file_name VARCHAR(255) NOT NULL,
  content_type VARCHAR(100) NOT NULL,
  content BYTEA NOT NULL,
  uploaded_by BIGINT NOT NULL REFERENCES users(id),
  uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  archive_status VARCHAR(16) NOT NULL DEFAULT 'ARCHIVED'
);
CREATE INDEX idx_hr_contract_files_employee ON hr_contract_files(employee_id, uploaded_at DESC);
