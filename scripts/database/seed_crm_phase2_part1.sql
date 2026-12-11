-- Pandora CRM phase 2 demonstration data
-- Part 1: Mall members, mall orders, ticket passes,
-- and offline orders.
-- Verification database only.

BEGIN;

SET LOCAL search_path TO public;

-- Prevent accidental execution against production.
DO $$
BEGIN
    IF current_database() <> 'pandora_v25_verify' THEN
        RAISE EXCEPTION
            'This script must run in pandora_v25_verify';
    END IF;
END $$;


-- =====================================================
-- 1. Select eligible existing customers
-- =====================================================

CREATE TEMP TABLE demo_crm2_customers
ON COMMIT DROP AS
SELECT
    c.id AS customer_id,
    c.owner_id,
    ROW_NUMBER() OVER (ORDER BY c.id) AS rn
FROM crm_customers c
JOIN users u ON u.id = c.owner_id
WHERE u.status = 'ACTIVE'
AND c.sensitive = false
AND c.linked_mall_member_id IS NULL
AND c.linked_ticket_card_id IS NULL
ORDER BY c.id
LIMIT 15;


-- Avoid partial or repeated imports.

DO $$
BEGIN
    IF (SELECT COUNT(*) FROM demo_crm2_customers) < 15 THEN
        RAISE EXCEPTION
            'Not enough eligible CRM customers';
    END IF;

    IF EXISTS (
        SELECT 1 FROM crm_mall_members
        WHERE member_id LIKE 'DEMO-CRM2-%'
    ) OR EXISTS (
        SELECT 1 FROM crm_ticket_passes
        WHERE card_id LIKE 'DEMO-CRM2-%'
    ) OR EXISTS (
        SELECT 1 FROM crm_offline_orders
        WHERE reference_no LIKE 'DEMO-CRM2-%'
    ) THEN
        RAISE EXCEPTION
            'CRM phase 2 demo data already exists';
    END IF;
END $$;


-- =====================================================
-- 2. Create 15 mall members
-- =====================================================

INSERT INTO crm_mall_members (member_id)
SELECT
    'DEMO-CRM2-M-' || customer_id
FROM demo_crm2_customers;


UPDATE crm_customers c
SET linked_mall_member_id =
        'DEMO-CRM2-M-' || d.customer_id,
    updated_at = now()
FROM demo_crm2_customers d
WHERE c.id = d.customer_id;


-- =====================================================
-- 3. Create 30 mall demonstration orders
-- =====================================================

INSERT INTO crm_mall_orders (
    member_id,
    order_number,
    product_summary,
    amount_fen,
    ordered_at,
    status
)
SELECT
    'DEMO-CRM2-M-' || d.customer_id,

    'DEMO-CRM2-O-' ||
        d.customer_id || '-' || g.n,

    CASE (d.rn + g.n) % 5
        WHEN 0 THEN '[演示] 企业活动物料 × 1'
        WHEN 1 THEN '[演示] 会员专享礼盒 × 2'
        WHEN 2 THEN '[演示] 精品茶礼组合 × 1'
        WHEN 3 THEN '[演示] 商务伴手礼 × 3'
        ELSE '[演示] 会员精选商品 × 1'
    END,

    19800 + ((d.rn + g.n) % 8) * 10000,

    now() - make_interval(
        days => (d.rn * 2 + g.n)::integer
    ),

    CASE (d.rn + g.n) % 5
        WHEN 0 THEN 'PENDING'
        WHEN 1 THEN 'PAID'
        WHEN 2 THEN 'SHIPPED'
        WHEN 3 THEN 'COMPLETED'
        ELSE 'CANCELLED'
    END

FROM demo_crm2_customers d
CROSS JOIN generate_series(1, 2) AS g(n);


-- =====================================================
-- 4. Create 10 annual ticket passes
-- =====================================================

INSERT INTO crm_ticket_passes (
    card_id,
    tier,
    valid_from,
    valid_until,
    total_count,
    used_count
)
SELECT
    'DEMO-CRM2-T-' || customer_id,

    CASE rn % 3
        WHEN 0 THEN '演示尊享年卡'
        WHEN 1 THEN '演示标准年卡'
        ELSE '演示精选年卡'
    END,

    CURRENT_DATE - 60,
    CURRENT_DATE + 305,

    CASE rn % 3
        WHEN 0 THEN 12
        WHEN 1 THEN 6
        ELSE 8
    END,

    0

FROM demo_crm2_customers
WHERE rn <= 10;


UPDATE crm_customers c
SET linked_ticket_card_id =
        'DEMO-CRM2-T-' || d.customer_id,
    updated_at = now()
FROM demo_crm2_customers d
WHERE c.id = d.customer_id
AND d.rn <= 10;


-- =====================================================
-- 5. Create 15 pending offline orders
-- =====================================================

INSERT INTO crm_offline_orders (
    customer_id,
    reference_no,
    summary,
    order_date,
    amount_fen,
    note,
    status,
    operator_id
)
SELECT
    customer_id,

    'DEMO-CRM2-OF-' || customer_id,

    CASE rn % 5
        WHEN 0 THEN '[演示] 企业商业参访服务'
        WHEN 1 THEN '[演示] 高端私宴预订'
        WHEN 2 THEN '[演示] 线下沙龙活动'
        WHEN 3 THEN '[演示] 演出观演服务'
        ELSE '[演示] 企业会员定制服务'
    END,

    CURRENT_DATE - rn::integer,

    100000 + rn * 20000,

    'CRM二期测试数据，非真实订单及营收',

    'PENDING',

    owner_id

FROM demo_crm2_customers;


-- =====================================================
-- 6. Validate inserted data before commit
-- =====================================================

DO $$
BEGIN
    IF (
        SELECT COUNT(*)
        FROM crm_mall_members
        WHERE member_id LIKE 'DEMO-CRM2-M-%'
    ) <> 15 THEN
        RAISE EXCEPTION 'Mall member count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_mall_orders
        WHERE order_number LIKE 'DEMO-CRM2-O-%'
    ) <> 30 THEN
        RAISE EXCEPTION 'Mall order count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_ticket_passes
        WHERE card_id LIKE 'DEMO-CRM2-T-%'
    ) <> 10 THEN
        RAISE EXCEPTION 'Ticket pass count mismatch';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM crm_offline_orders
        WHERE reference_no LIKE 'DEMO-CRM2-OF-%'
    ) <> 15 THEN
        RAISE EXCEPTION 'Offline order count mismatch';
    END IF;

    RAISE NOTICE
        'CRM phase 2 part 1 validation passed';
END $$;

COMMIT;