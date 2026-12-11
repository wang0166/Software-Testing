-- Pandora CRM Phase 2 demonstration data
-- Part 2: Benefits, redemptions, ticket uses
-- and customer service requests.
-- Verification database only.

BEGIN;

SET LOCAL search_path TO public;

-- =====================================================
-- 1. Safety checks
-- =====================================================

DO $$
BEGIN
    IF current_database() <> 'pandora_v25_verify' THEN
        RAISE EXCEPTION
            'This script must run in pandora_v25_verify';
    END IF;
END $$;

LOCK TABLE
    crm_customers,
    crm_benefits,
    crm_ticket_passes,
    crm_benefit_redemptions,
    crm_ticket_pass_uses,
    crm_service_requests
IN SHARE ROW EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM crm_benefits
        WHERE title LIKE 'DEMO-CRM2-%'
    ) OR EXISTS (
        SELECT 1 FROM crm_benefit_redemptions
        WHERE note LIKE 'DEMO-CRM2-%'
    ) OR EXISTS (
        SELECT 1 FROM crm_ticket_pass_uses
        WHERE event_name LIKE 'DEMO-CRM2-%'
    ) OR EXISTS (
        SELECT 1 FROM crm_service_requests
        WHERE reason LIKE 'DEMO-CRM2-%'
    ) THEN
        RAISE EXCEPTION
            'CRM phase 2 part 2 data already exists';
    END IF;
END $$;


-- =====================================================
-- 2. Select existing demonstration annual passes
-- =====================================================

CREATE TEMP TABLE demo_crm2_passes
ON COMMIT DROP AS
SELECT
    c.id AS customer_id,
    c.owner_id,
    p.card_id,
    p.total_count,
    ROW_NUMBER() OVER (ORDER BY c.id) AS rn
FROM crm_customers c
JOIN crm_ticket_passes p
    ON p.card_id = c.linked_ticket_card_id
JOIN users u
    ON u.id = c.owner_id
WHERE p.card_id LIKE 'DEMO-CRM2-T-%'
AND p.used_count = 0
AND p.total_count >= 2
AND CURRENT_DATE BETWEEN p.valid_from AND p.valid_until
AND u.status = 'ACTIVE'
AND c.sensitive = false;

DO $$
BEGIN
    IF (SELECT COUNT(*) FROM demo_crm2_passes) <> 10 THEN
        RAISE EXCEPTION
            'Expected exactly 10 eligible demonstration passes';
    END IF;
END $$;


-- =====================================================
-- 3. Preserve existing benefit data for comparison
-- =====================================================

CREATE TEMP TABLE demo_crm2_original_benefits
ON COMMIT DROP AS
SELECT *
FROM crm_benefits;


-- =====================================================
-- 4. Create 10 isolated demonstration benefits
-- =====================================================

WITH inserted AS (
    INSERT INTO crm_benefits (
        customer_id,
        title,
        total_count,
        used_count,
        service_status,
        annual_card
    )
    SELECT
        customer_id,
        'DEMO-CRM2-演出年卡专享观演权益',
        total_count,
        0,
        'PENDING',
        true
    FROM demo_crm2_passes
    RETURNING id, customer_id
)
SELECT *
FROM inserted;

CREATE TEMP TABLE demo_crm2_benefits
ON COMMIT DROP AS
SELECT
    b.id AS benefit_id,
    p.customer_id,
    p.owner_id,
    p.card_id,
    p.rn
FROM demo_crm2_passes p
JOIN crm_benefits b
    ON b.customer_id = p.customer_id
WHERE b.title = 'DEMO-CRM2-演出年卡专享观演权益';


-- =====================================================
-- 5. Create 20 benefit redemption records
-- =====================================================

INSERT INTO crm_benefit_redemptions (
    benefit_id,
    customer_id,
    operator_id,
    activity_id,
    note,
    redeemed_at
)
SELECT
    b.benefit_id,
    b.customer_id,
    b.owner_id,
    NULL,
    'DEMO-CRM2-核销-' ||
        b.customer_id || '-' || g.n ||
        '（模拟观演，非真实交易）',
    now() - make_interval(days => g.n * 7)
FROM demo_crm2_benefits b
CROSS JOIN generate_series(1, 2) AS g(n);


-- =====================================================
-- 6. Create 20 linked annual pass usage records
-- =====================================================

INSERT INTO crm_ticket_pass_uses (
    card_id,
    activity_id,
    event_name,
    used_at,
    redemption_id
)
SELECT
    b.card_id,
    NULL,
    'DEMO-CRM2-演出演示场次-' || r.id,
    r.redeemed_at,
    r.id
FROM crm_benefit_redemptions r
JOIN demo_crm2_benefits b
    ON b.benefit_id = r.benefit_id
WHERE r.note LIKE 'DEMO-CRM2-%';


-- =====================================================
-- 7. Synchronize benefit usage counters
-- =====================================================

UPDATE crm_benefits b
SET
    used_count = x.used_count,
    service_status = CASE
        WHEN x.used_count = b.total_count
            THEN 'COMPLETED'
        ELSE 'IN_PROGRESS'
    END,
    updated_at = now()
FROM (
    SELECT
        r.benefit_id,
        COUNT(*)::integer AS used_count
    FROM crm_benefit_redemptions r
    JOIN demo_crm2_benefits d
        ON d.benefit_id = r.benefit_id
    GROUP BY r.benefit_id
) x
WHERE b.id = x.benefit_id;


-- =====================================================
-- 8. Synchronize annual pass usage counters
-- =====================================================

UPDATE crm_ticket_passes p
SET used_count = x.used_count
FROM (
    SELECT
        u.card_id,
        COUNT(*)::integer AS used_count
    FROM crm_ticket_pass_uses u
    JOIN demo_crm2_passes d
        ON d.card_id = u.card_id
    GROUP BY u.card_id
) x
WHERE p.card_id = x.card_id;


-- =====================================================
-- 9. Create four benefit configuration requests
-- =====================================================

INSERT INTO crm_service_requests (
    customer_id,
    type,
    target_id,
    reason,
    status,
    operator_id,
    source
)
SELECT
    customer_id,
    'BENEFIT_CONFIG',
    benefit_id::text,
    'DEMO-CRM2-演示权益补发申请：申请增加观演权益',
    'PENDING',
    owner_id,
    'MOBILE'
FROM demo_crm2_benefits
WHERE rn BETWEEN 1 AND 4;


-- =====================================================
-- 10. Create four redemption correction requests
-- =====================================================

INSERT INTO crm_service_requests (
    customer_id,
    type,
    target_id,
    reason,
    status,
    operator_id,
    source
)
SELECT
    b.customer_id,
    'REDEMPTION_REVERSAL',
    r.id::text,
    'DEMO-CRM2-演示核销纠错申请：核销记录待复核',
    'PENDING',
    b.owner_id,
    'MOBILE'
FROM demo_crm2_benefits b
JOIN LATERAL (
    SELECT id
    FROM crm_benefit_redemptions
    WHERE benefit_id = b.benefit_id
    ORDER BY id
    LIMIT 1
) r ON true
WHERE b.rn BETWEEN 5 AND 8;


-- =====================================================
-- 11. Create four annual pass renewal requests
-- =====================================================

INSERT INTO crm_service_requests (
    customer_id,
    type,
    target_id,
    reason,
    status,
    operator_id,
    source
)
SELECT
    customer_id,
    'TICKET_RENEWAL',
    card_id,
    'DEMO-CRM2-演示年卡续期申请：申请延长有效期',
    'PENDING',
    owner_id,
    'MOBILE'
FROM demo_crm2_benefits
WHERE rn BETWEEN 7 AND 10;


-- =====================================================
-- 12. Validate data integrity before commit
-- =====================================================

DO $$
BEGIN
    IF (
        SELECT COUNT(*)
        FROM demo_crm2_benefits
    ) <> 10 THEN
        RAISE EXCEPTION 'Benefit count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_benefit_redemptions
        WHERE note LIKE 'DEMO-CRM2-%'
    ) <> 20 THEN
        RAISE EXCEPTION 'Redemption count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_ticket_pass_uses
        WHERE event_name LIKE 'DEMO-CRM2-%'
    ) <> 20 THEN
        RAISE EXCEPTION 'Ticket use count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_service_requests
        WHERE reason LIKE 'DEMO-CRM2-%'
    ) <> 12 THEN
        RAISE EXCEPTION 'Service request count mismatch';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM demo_crm2_benefits d
        JOIN crm_benefits b
            ON b.id = d.benefit_id
        JOIN crm_ticket_passes p
            ON p.card_id = d.card_id
        WHERE b.used_count <> 2
           OR p.used_count <> 2
           OR b.used_count > b.total_count
           OR p.used_count > p.total_count
           OR b.total_count <> p.total_count
    ) THEN
        RAISE EXCEPTION 'Usage counter mismatch';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM demo_crm2_original_benefits old
        LEFT JOIN crm_benefits b
            ON b.id = old.id
        WHERE to_jsonb(old)
            IS DISTINCT FROM to_jsonb(b)
    ) THEN
        RAISE EXCEPTION
            'Original benefit data was modified';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM crm_ticket_pass_uses t
        JOIN crm_benefit_redemptions r
            ON r.id = t.redemption_id
        JOIN crm_customers c
            ON c.id = r.customer_id
        WHERE t.event_name LIKE 'DEMO-CRM2-%'
        AND t.card_id IS DISTINCT FROM c.linked_ticket_card_id
    ) THEN
        RAISE EXCEPTION
            'Ticket and redemption customer mismatch';
    END IF;

    RAISE NOTICE
        'CRM phase 2 part 2 validation passed';
END $$;

COMMIT;