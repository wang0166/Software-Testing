-- Identity ownership is provided by a verified mall/ticket integration or a prior link.
ALTER TABLE crm_mall_members ADD COLUMN verified_customer_id BIGINT REFERENCES crm_customers(id);
ALTER TABLE crm_ticket_passes ADD COLUMN verified_customer_id BIGINT REFERENCES crm_customers(id);

UPDATE crm_mall_members m SET verified_customer_id = c.id
FROM crm_customers c WHERE c.linked_mall_member_id = m.member_id;
UPDATE crm_mall_members m SET verified_customer_id = proven.customer_id
FROM (
  SELECT member_id, MIN(customer_id) AS customer_id
  FROM crm_mall_import_rows
  WHERE member_id IS NOT NULL AND customer_id IS NOT NULL AND imported_order_id IS NOT NULL
  GROUP BY member_id HAVING COUNT(DISTINCT customer_id) = 1
) proven WHERE m.member_id = proven.member_id AND m.verified_customer_id IS NULL;
UPDATE crm_ticket_passes p SET verified_customer_id = c.id
FROM crm_customers c WHERE c.linked_ticket_card_id = p.card_id;

CREATE INDEX idx_crm_mall_verified_customer ON crm_mall_members(verified_customer_id);
CREATE INDEX idx_crm_ticket_verified_customer ON crm_ticket_passes(verified_customer_id);
