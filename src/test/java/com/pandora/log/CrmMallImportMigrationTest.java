package com.pandora.log;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.*;

import javax.sql.DataSource;
import java.sql.*;

import static org.junit.jupiter.api.Assertions.*;

class CrmMallImportMigrationTest {

    private static EmbeddedPostgres postgres;
    private static DataSource source;
    private static Flyway flyway;

    private static int upgradeCount;
    private static long usersBefore;
    private static long customersBefore;
    private static long benefitsBefore;

    private Connection connection;

    private long operatorId;
    private long customerId;
    private long benefitId;

    @BeforeAll
    static void startDatabase() throws Exception {

        postgres = EmbeddedPostgres.start();
        source = postgres.getPostgresDatabase();

        Flyway.configure()
                .dataSource(source)
                .target("25")
                .load()
                .migrate();

        try (Connection c = source.getConnection()) {

            usersBefore = count(c, "users");
            customersBefore = count(c, "crm_customers");
            benefitsBefore = count(c, "crm_benefits");

            // Create historical data before V26.
            try (Statement s = c.createStatement()) {

                s.executeUpdate("""
                    INSERT INTO crm_mall_members(member_id)
                    VALUES ('V26-LEGACY-MEMBER')
                    """);

                s.executeUpdate("""
                    INSERT INTO crm_mall_orders(
                        member_id,
                        order_number,
                        product_summary,
                        amount_fen,
                        ordered_at,
                        status
                    )
                    VALUES (
                        'V26-LEGACY-MEMBER',
                        'V26-LEGACY-ORDER',
                        'Historical order',
                        12000,
                        now(),
                        'COMPLETED'
                    )
                    """);
            }
        }

        flyway = Flyway.configure()
                .dataSource(source)
                .target("26")
                .cleanDisabled(true)
                .validateOnMigrate(true)
                .load();

        upgradeCount = flyway.migrate().migrationsExecuted;

        flyway.validate();
    }

    @AfterAll
    static void stopDatabase() throws Exception {
        if (postgres != null) {
            postgres.close();
        }
    }

    @BeforeEach
    void prepareTransaction() throws Exception {

        connection = source.getConnection();
        connection.setAutoCommit(false);

        operatorId = number("""
            SELECT id
            FROM users
            ORDER BY id
            LIMIT 1
            """);

        customerId = number("""
            INSERT INTO crm_customers(
                name, category, business, owner_id
            )
            VALUES (
                'V26 Test Customer',
                'PERSON',
                'MALL',
                %d
            )
            RETURNING id
            """.formatted(operatorId));

        benefitId = number("""
            INSERT INTO crm_benefits(
                customer_id, title, total_count,
                used_count, service_status
            )
            VALUES (
                %d, 'V26 Test Benefit',
                10, 2, 'IN_PROGRESS'
            )
            RETURNING id
            """.formatted(customerId));
    }

    @AfterEach
    void rollbackTransaction() throws Exception {

        if (connection != null) {
            try {
                connection.rollback();
            } finally {
                connection.close();
            }
        }
    }

    // =================================================
    // SQL helpers
    // =================================================

    private static long count(
            Connection c,
            String table
    ) throws SQLException {

        try (
            Statement s = c.createStatement();
            ResultSet r = s.executeQuery(
                    "SELECT COUNT(*) FROM " + table
            )
        ) {
            assertTrue(r.next());
            return r.getLong(1);
        }
    }

    private long number(String sql) throws SQLException {

        try (
            Statement s = connection.createStatement();
            ResultSet r = s.executeQuery(sql)
        ) {
            assertTrue(r.next(), "Expected one result row");
            return r.getLong(1);
        }
    }

    private String text(String sql) throws SQLException {

        try (
            Statement s = connection.createStatement();
            ResultSet r = s.executeQuery(sql)
        ) {
            assertTrue(r.next(), "Expected one result row");
            return r.getString(1);
        }
    }

    private int execute(String sql) throws SQLException {

        try (Statement s = connection.createStatement()) {
            return s.executeUpdate(sql);
        }
    }

    private void expectViolation(
            String sqlState,
            String sql
    ) throws SQLException {

        Savepoint savepoint = connection.setSavepoint();

        try {

            SQLException error = assertThrows(
                    SQLException.class,
                    () -> execute(sql)
            );

            assertEquals(
                    sqlState,
                    error.getSQLState(),
                    error.getMessage()
            );

        } finally {

            connection.rollback(savepoint);
            connection.releaseSavepoint(savepoint);
        }
    }

    private void createMember() throws SQLException {

        execute("""
            INSERT INTO crm_mall_members(member_id)
            VALUES ('V26-TEST-MEMBER')
            """);
    }

    private long createOrder() throws SQLException {

        createMember();

        return number("""
            INSERT INTO crm_mall_orders(
                member_id,
                order_number,
                product_summary,
                amount_fen,
                ordered_at,
                status
            )
            VALUES (
                'V26-TEST-MEMBER',
                'V26-TEST-ORDER',
                'Test product',
                15000,
                now(),
                'COMPLETED'
            )
            RETURNING id
            """);
    }

    private long createBatch() throws SQLException {

        return number("""
            INSERT INTO crm_mall_import_batches(
                batch_no,
                file_name,
                operator_id
            )
            VALUES (
                'V26-TEST-BATCH',
                'mall-test.xlsx',
                %d
            )
            RETURNING id
            """.formatted(operatorId));
    }

    private long createOfflineOrder() throws SQLException {

        return number("""
            INSERT INTO crm_offline_orders(
                customer_id,
                reference_no,
                summary,
                order_date,
                amount_fen,
                operator_id
            )
            VALUES (
                %d,
                'V26-OFFLINE-TEST',
                'Offline test order',
                CURRENT_DATE,
                20000,
                %d
            )
            RETURNING id
            """.formatted(customerId, operatorId));
    }

    private long createRedemption() throws SQLException {

        return number("""
            INSERT INTO crm_benefit_redemptions(
                benefit_id,
                customer_id,
                operator_id,
                note
            )
            VALUES (
                %d, %d, %d,
                'V26 redemption test'
            )
            RETURNING id
            """.formatted(
                benefitId,
                customerId,
                operatorId
        ));
    }

    private long createRequest(
            long redemptionId
    ) throws SQLException {

        return number("""
            INSERT INTO crm_service_requests(
                customer_id,
                type,
                target_id,
                reason,
                operator_id
            )
            VALUES (
                %d,
                'REDEMPTION_REVERSAL',
                '%d',
                'V26 reversal test',
                %d
            )
            RETURNING id
            """.formatted(
                customerId,
                redemptionId,
                operatorId
        ));
    }

    // =================================================
    // 01. V25 to V26 migration
    // =================================================

    @Test
    void migratesV25ToV26() {

        assertEquals(1, upgradeCount);

        assertEquals(
                "26",
                flyway.info()
                        .current()
                        .getVersion()
                        .getVersion()
        );

        assertEquals(
                0,
                flyway.info().pending().length
        );

        assertDoesNotThrow(() -> flyway.validate());
    }

    // =================================================
    // 02. Historical data preservation
    // =================================================

    @Test
    void preservesHistoricalBusinessData()
            throws SQLException {

        assertEquals(
                usersBefore,
                count(connection, "users")
        );

        // One customer and one benefit were added
        // by this test's transaction.
        assertEquals(
                customersBefore + 1,
                count(connection, "crm_customers")
        );

        assertEquals(
                benefitsBefore + 1,
                count(connection, "crm_benefits")
        );

        assertEquals(
                12000,
                number("""
                    SELECT amount_fen
                    FROM crm_mall_orders
                    WHERE order_number =
                        'V26-LEGACY-ORDER'
                    """)
        );

        assertNull(text("""
            SELECT paid_amount_fen::text
            FROM crm_mall_orders
            WHERE order_number = 'V26-LEGACY-ORDER'
            """));

        assertEquals(
                "V26-LEGACY-MEMBER",
                text("""
                    SELECT member_id
                    FROM crm_mall_orders
                    WHERE order_number =
                        'V26-LEGACY-ORDER'
                    """)
        );
    }

    // =================================================
    // 03. Migration idempotency
    // =================================================

    @Test
    void keepsMigrationIdempotent() {

        assertEquals(
                0,
                flyway.migrate().migrationsExecuted
        );
    }

    // =================================================
    // 04. Mall member fields
    // =================================================

    @Test
    void storesExtendedMallMemberFields()
            throws SQLException {

        execute("""
            INSERT INTO crm_mall_members(
                member_id,
                user_name,
                member_expires_on,
                member_note,
                saved_amount_fen,
                activity_count,
                non_winning_count
            )
            VALUES (
                'V26-MEMBER-04',
                'Test Member',
                DATE '2027-12-31',
                'Member note',
                3500,
                8,
                3
            )
            """);

        assertEquals(
                "Test Member",
                text("""
                    SELECT user_name
                    FROM crm_mall_members
                    WHERE member_id = 'V26-MEMBER-04'
                    """)
        );

        assertEquals(
                3500,
                number("""
                    SELECT saved_amount_fen
                    FROM crm_mall_members
                    WHERE member_id = 'V26-MEMBER-04'
                    """)
        );

        assertEquals(
                8,
                number("""
                    SELECT activity_count
                    FROM crm_mall_members
                    WHERE member_id = 'V26-MEMBER-04'
                    """)
        );

        assertEquals(
                3,
                number("""
                    SELECT non_winning_count
                    FROM crm_mall_members
                    WHERE member_id = 'V26-MEMBER-04'
                    """)
        );

        assertEquals(
                "2027-12-31",
                text("""
                    SELECT member_expires_on::text
                    FROM crm_mall_members
                    WHERE member_id = 'V26-MEMBER-04'
                    """)
        );
    }

    // =================================================
    // 05. Mall order fields
    // =================================================

    @Test
    void storesPaymentAndLogisticsFields()
            throws SQLException {

        long orderId = createOrder();

        execute("""
            UPDATE crm_mall_orders
            SET transaction_number = '0000123456',
                paid_amount_fen = 12000,
                payment_status = 'PAID',
                recipient_name = 'Test Recipient',
                recipient_phone = '00123456789',
                recipient_address = 'Test Address',
                courier_company = 'Test Courier',
                tracking_number = '000987654'
            WHERE id = %d
            """.formatted(orderId));

        assertEquals(
                12000,
                number("""
                    SELECT paid_amount_fen
                    FROM crm_mall_orders
                    WHERE id = %d
                    """.formatted(orderId))
        );

        assertEquals(
                "0000123456",
                text("""
                    SELECT transaction_number
                    FROM crm_mall_orders
                    WHERE id = %d
                    """.formatted(orderId))
        );

        assertEquals(
                "000987654",
                text("""
                    SELECT tracking_number
                    FROM crm_mall_orders
                    WHERE id = %d
                    """.formatted(orderId))
        );
    }

    // =================================================
    // 06. Negative paid amount
    // =================================================

    @Test
    void rejectsNegativePaidAmount()
            throws SQLException {

        long orderId = createOrder();

        expectViolation(
                "23514",
                """
                UPDATE crm_mall_orders
                SET paid_amount_fen = -1
                WHERE id = %d
                """.formatted(orderId)
        );
    }

    // =================================================
    // 07. Duplicate order number
    // =================================================

    @Test
    void rejectsDuplicateOrderNumber()
            throws SQLException {

        createOrder();

        expectViolation(
                "23505",
                """
                INSERT INTO crm_mall_orders(
                    member_id,
                    order_number,
                    product_summary,
                    amount_fen,
                    ordered_at,
                    status
                )
                VALUES (
                    'V26-TEST-MEMBER',
                    'V26-TEST-ORDER',
                    'Duplicate order',
                    100,
                    now(),
                    'PENDING'
                )
                """
        );
    }

    // =================================================
    // 08. Unique import batch number
    // =================================================

    @Test
    void rejectsDuplicateBatchNumber()
            throws SQLException {

        createBatch();

        expectViolation(
                "23505",
                """
                INSERT INTO crm_mall_import_batches(
                    batch_no, file_name, operator_id
                )
                VALUES (
                    'V26-TEST-BATCH',
                    'duplicate.xlsx',
                    %d
                )
                """.formatted(operatorId)
        );
    }

    // =================================================
    // 09. Invalid batch status
    // =================================================

    @Test
    void rejectsInvalidBatchStatus()
            throws SQLException {

        long batchId = createBatch();

        assertEquals(
                "PREVIEW",
                text("""
                    SELECT status
                    FROM crm_mall_import_batches
                    WHERE id = %d
                    """.formatted(batchId))
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_mall_import_batches
                SET status = 'UNKNOWN'
                WHERE id = %d
                """.formatted(batchId)
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_mall_import_batches
                SET status = 'COMMITTED'
                WHERE id = %d
                """.formatted(batchId)
        );
    }

    // =================================================
    // 10. File SHA-256 constraint
    // =================================================

    @Test
    void validatesFileSha256()
            throws SQLException {

        long batchId = createBatch();

        expectViolation(
                "23514",
                """
                UPDATE crm_mall_import_batches
                SET file_sha256 = 'invalid-hash'
                WHERE id = %d
                """.formatted(batchId)
        );

        assertEquals(
                1,
                execute("""
                    UPDATE crm_mall_import_batches
                    SET file_sha256 = repeat('a', 64)
                    WHERE id = %d
                    """.formatted(batchId))
        );
    }

    // =================================================
    // 11. Duplicate preview row
    // =================================================

    @Test
    void rejectsDuplicateSourceRow()
            throws SQLException {

        long batchId = createBatch();

        String sql = """
            INSERT INTO crm_mall_import_rows(
                batch_id,
                source_row_number,
                raw_data
            )
            VALUES (%d, 2, '{}'::jsonb)
            """.formatted(batchId);

        assertEquals(1, execute(sql));

        expectViolation("23505", sql);
    }

    // =================================================
    // 12. Invalid JSON types
    // =================================================

    @Test
    void rejectsInvalidJsonTypes()
            throws SQLException {

        long batchId = createBatch();

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data
                )
                VALUES (%d, 2, '[]'::jsonb)
                """.formatted(batchId)
        );

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    parsed_data
                )
                VALUES (
                    %d, 3,
                    '{}'::jsonb,
                    '[]'::jsonb
                )
                """.formatted(batchId)
        );

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    validation_errors
                )
                VALUES (
                    %d, 4,
                    '{}'::jsonb,
                    '{}'::jsonb
                )
                """.formatted(batchId)
        );
    }

    // =================================================
    // 13. READY row requires customer
    // =================================================

    @Test
    void rejectsReadyRowWithoutCustomer()
            throws SQLException {

        long batchId = createBatch();

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    member_id,
                    order_number,
                    status
                )
                VALUES (
                    %d, 2,
                    '{}'::jsonb,
                    'V26-MEMBER',
                    'V26-ORDER',
                    'READY'
                )
                """.formatted(batchId)
        );
    }

    // =================================================
    // 14. READY row requires no errors
    // =================================================

    @Test
    void rejectsReadyRowWithValidationErrors()
            throws SQLException {

        long batchId = createBatch();

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    customer_id,
                    member_id,
                    order_number,
                    status,
                    validation_errors
                )
                VALUES (
                    %d, 2,
                    '{}'::jsonb,
                    %d,
                    'V26-MEMBER',
                    'V26-ORDER',
                    'READY',
                    '["invalid amount"]'::jsonb
                )
                """.formatted(
                    batchId,
                    customerId
                )
        );

        assertEquals(
                1,
                execute("""
                    INSERT INTO crm_mall_import_rows(
                        batch_id,
                        source_row_number,
                        raw_data,
                        customer_id,
                        member_id,
                        order_number,
                        status
                    )
                    VALUES (
                        %d, 2,
                        '{}'::jsonb,
                        %d,
                        'V26-MEMBER',
                        'V26-ORDER',
                        'READY'
                    )
                    """.formatted(
                        batchId,
                        customerId
                ))
        );
    }

    // =================================================
    // 15. Imported order traceability
    // =================================================

    @Test
    void enforcesImportedOrderTraceability()
            throws SQLException {

        long batchId = createBatch();
        long orderId = createOrder();

        expectViolation(
                "23514",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    status
                )
                VALUES (
                    %d, 2,
                    '{}'::jsonb,
                    'IMPORTED'
                )
                """.formatted(batchId)
        );

        assertEquals(
                1,
                execute("""
                    INSERT INTO crm_mall_import_rows(
                        batch_id,
                        source_row_number,
                        raw_data,
                        status,
                        imported_order_id
                    )
                    VALUES (
                        %d, 2,
                        '{}'::jsonb,
                        'IMPORTED',
                        %d
                    )
                    """.formatted(
                        batchId,
                        orderId
                    ))
        );

        expectViolation(
                "23505",
                """
                INSERT INTO crm_mall_import_rows(
                    batch_id,
                    source_row_number,
                    raw_data,
                    status,
                    imported_order_id
                )
                VALUES (
                    %d, 3,
                    '{}'::jsonb,
                    'IMPORTED',
                    %d
                )
                """.formatted(
                    batchId,
                    orderId
                )
        );
    }

    // =================================================
    // 16. Offline order version
    // =================================================

    @Test
    void supportsOfflineOrderVersion()
            throws SQLException {

        long orderId = createOfflineOrder();

        assertEquals(
                0,
                number("""
                    SELECT version
                    FROM crm_offline_orders
                    WHERE id = %d
                    """.formatted(orderId))
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_offline_orders
                SET version = -1
                WHERE id = %d
                """.formatted(orderId)
        );

        String update = """
            UPDATE crm_offline_orders
            SET version = version + 1
            WHERE id = %d AND version = 0
            """.formatted(orderId);

        assertEquals(1, execute(update));
        assertEquals(0, execute(update));
    }

    // =================================================
    // 17. Service request version
    // =================================================

    @Test
    void supportsServiceRequestVersion()
            throws SQLException {

        long requestId = createRequest(
                createRedemption()
        );

        assertEquals(
                0,
                number("""
                    SELECT version
                    FROM crm_service_requests
                    WHERE id = %d
                    """.formatted(requestId))
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_service_requests
                SET version = -1
                WHERE id = %d
                """.formatted(requestId)
        );

        String update = """
            UPDATE crm_service_requests
            SET version = version + 1
            WHERE id = %d AND version = 0
            """.formatted(requestId);

        assertEquals(1, execute(update));
        assertEquals(0, execute(update));
    }

    // =================================================
    // 18. Structured request and result
    // =================================================

    @Test
    void validatesStructuredRequestData()
            throws SQLException {

        long requestId = createRequest(
                createRedemption()
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_service_requests
                SET request_data = '[]'::jsonb
                WHERE id = %d
                """.formatted(requestId)
        );

        expectViolation(
                "23514",
                """
                UPDATE crm_service_requests
                SET result_data = 'true'::jsonb
                WHERE id = %d
                """.formatted(requestId)
        );

        assertEquals(
                1,
                execute("""
                    UPDATE crm_service_requests
                    SET request_data =
                            '{"quantity":1}'::jsonb,
                        result_data =
                            '{"restored":1}'::jsonb
                    WHERE id = %d
                    """.formatted(requestId))
        );

        assertEquals(
                "1",
                text("""
                    SELECT request_data ->> 'quantity'
                    FROM crm_service_requests
                    WHERE id = %d
                    """.formatted(requestId))
        );
    }

    // =================================================
    // 19. Redemption reversal metadata
    // =================================================

    @Test
    void enforcesReversalMetadata()
            throws SQLException {

        long redemptionId = createRedemption();
        long requestId = createRequest(redemptionId);

        expectViolation(
                "23514",
                """
                UPDATE crm_benefit_redemptions
                SET reversed_at = now()
                WHERE id = %d
                """.formatted(redemptionId)
        );

        assertEquals(
                1,
                execute("""
                    UPDATE crm_benefit_redemptions
                    SET reversed_at = redeemed_at
                            + interval '1 second',
                        reversed_by = %d,
                        reversal_reason = 'Correction',
                        reversal_request_id = %d
                    WHERE id = %d
                    """.formatted(
                        operatorId,
                        requestId,
                        redemptionId
                    ))
        );

        assertEquals(
                "Correction",
                text("""
                    SELECT reversal_reason
                    FROM crm_benefit_redemptions
                    WHERE id = %d
                    """.formatted(redemptionId))
        );

        assertEquals(
                1,
                number("""
                    SELECT COUNT(*)
                    FROM crm_benefit_redemptions
                    WHERE id = %d
                      AND reversed_at IS NOT NULL
                    """.formatted(redemptionId))
        );
    }

    // =================================================
    // 20. Unique reversal request
    // =================================================

    @Test
    void rejectsDuplicateReversalRequest()
            throws SQLException {

        long firstId = createRedemption();
        long secondId = createRedemption();

        long requestId = createRequest(firstId);

        String template = """
            UPDATE crm_benefit_redemptions
            SET reversed_at =
                    redeemed_at + interval '1 second',
                reversed_by = %d,
                reversal_reason = 'Correction',
                reversal_request_id = %d
            WHERE id = %d
            """;

        assertEquals(
                1,
                execute(template.formatted(
                    operatorId,
                    requestId,
                    firstId
                ))
        );

        expectViolation(
                "23505",
                template.formatted(
                    operatorId,
                    requestId,
                    secondId
                )
        );
    }
}