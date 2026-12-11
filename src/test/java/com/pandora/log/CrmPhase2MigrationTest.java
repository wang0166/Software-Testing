package com.pandora.log;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.*;

import java.sql.*;

import static org.junit.jupiter.api.Assertions.*;

class CrmPhase2MigrationTest {

    private static EmbeddedPostgres postgres;
    private static Flyway flyway;

    private Connection connection;

    private long customerId;
    private long operatorId;

    @BeforeAll
    static void startDatabase() throws Exception {
        postgres = EmbeddedPostgres.start();

        flyway = Flyway.configure()
                .dataSource(postgres.getPostgresDatabase())
                .target("25")
                .load();

        flyway.migrate();
    }

    @AfterAll
    static void stopDatabase() throws Exception {
        if (postgres != null) {
            postgres.close();
        }
    }

   @BeforeEach
void prepareTest() throws Exception {
    connection = postgres.getPostgresDatabase()
            .getConnection();

    connection.setAutoCommit(false);

    // Select an existing active employee.
    operatorId = scalar("""
            SELECT MIN(id)
            FROM users
            WHERE status = 'ACTIVE'
            AND department_id IS NOT NULL
            AND team_id IS NOT NULL
            """);

    assertTrue(operatorId > 0,
            "Test operator must exist");

    // Create an isolated CRM customer fixture.
    try (PreparedStatement statement =
                 connection.prepareStatement("""
            INSERT INTO crm_customers (
                name,
                category,
                business,
                member_tier,
                member_expires_at,
                masked_contact,
                owner_id,
                department_id,
                team_id,
                remark,
                sensitive
            )
            SELECT
                'CRM Test Customer',
                'COMPANY',
                'Database integration test',
                'Test Member',
                CURRENT_DATE + 365,
                '',
                u.id,
                u.department_id,
                u.team_id,
                'Temporary test fixture',
                false
            FROM users u
            WHERE u.id = ?
            RETURNING id
            """)) {

        statement.setLong(1, operatorId);

        try (ResultSet result = statement.executeQuery()) {
            assertTrue(result.next(),
                    "Test customer creation failed");

            customerId = result.getLong(1);
        }
    }

    assertTrue(customerId > 0,
            "Test customer must exist");
}

    @AfterEach
    void rollbackTest() throws Exception {
        if (connection != null) {
            try {
                connection.rollback();
            } finally {
                connection.close();
            }
        }
    }

    private long scalar(String sql) throws SQLException {
        try (
                Statement statement =
                        connection.createStatement();
                ResultSet result =
                        statement.executeQuery(sql)
        ) {
            assertTrue(result.next());
            return result.getLong(1);
        }
    }

    private int execute(String sql, Object... args)
            throws SQLException {

        try (PreparedStatement statement =
                     connection.prepareStatement(sql)) {

            for (int i = 0; i < args.length; i++) {
                statement.setObject(i + 1, args[i]);
            }

            return statement.executeUpdate();
        }
    }

    private void expectSqlError(
            String expectedState,
            String sql,
            Object... args
    ) throws SQLException {

        Savepoint savepoint = connection.setSavepoint();

        try {
            SQLException error = assertThrows(
                    SQLException.class,
                    () -> execute(sql, args)
            );

            assertEquals(
                    expectedState,
                    error.getSQLState()
            );
        } finally {
            connection.rollback(savepoint);
            connection.releaseSavepoint(savepoint);
        }
    }

    private int insertOrder(
            long customer,
            long amount,
            String status
    ) throws SQLException {

        return execute("""
                INSERT INTO crm_offline_orders
                (
                    customer_id,
                    reference_no,
                    summary,
                    order_date,
                    amount_fen,
                    operator_id,
                    status
                )
                VALUES (?, ?, ?, CURRENT_DATE, ?, ?, ?)
                """,
                customer,
                "CRM-TEST-001",
                "Database test order",
                amount,
                operatorId,
                status
        );
    }

    private int insertRequest(
            String type,
            String target
    ) throws SQLException {

        return execute("""
                INSERT INTO crm_service_requests
                (
                    customer_id,
                    type,
                    target_id,
                    reason,
                    operator_id
                )
                VALUES (?, ?, ?, ?, ?)
                """,
                customerId,
                type,
                target,
                "Database test request",
                operatorId
        );
    }

    // CRM-DB-01
    @Test
    void databaseVersionIsV25() {
        assertEquals(
                "25",
                flyway.info()
                        .current()
                        .getVersion()
                        .getVersion()
        );

        assertEquals(
                0,
                flyway.info().pending().length
        );
    }

    // CRM-DB-02
    @Test
    void createsAllNewTables() throws Exception {

        assertEquals(3L, scalar("""
                SELECT COUNT(*)
                FROM information_schema.tables
                WHERE table_schema = 'public'
                AND table_name IN (
                    'crm_offline_orders',
                    'crm_service_requests',
                    'user_permissions'
                )
                """));
    }

    // CRM-DB-03
    @Test
    void acceptsValidOfflineOrder() throws Exception {

        assertEquals(
                1,
                insertOrder(
                        customerId,
                        128000L,
                        "PENDING"
                )
        );

        assertEquals(1L, scalar("""
                SELECT COUNT(*)
                FROM crm_offline_orders
                WHERE reference_no = 'CRM-TEST-001'
                AND amount_fen = 128000
                AND status = 'PENDING'
                """));
    }

    // CRM-DB-04
    @Test
    void rejectsNegativeOrderAmount() throws Exception {

        SQLException error = assertThrows(
                SQLException.class,
                () -> insertOrder(
                        customerId,
                        -100L,
                        "PENDING"
                )
        );

        assertEquals("23514", error.getSQLState());
    }

    // CRM-DB-05
    @Test
    void rejectsUnknownCustomer() throws Exception {

        SQLException error = assertThrows(
                SQLException.class,
                () -> insertOrder(
                        Long.MAX_VALUE,
                        100L,
                        "PENDING"
                )
        );

        assertEquals("23503", error.getSQLState());
    }

    // CRM-DB-06
    @Test
    void rejectsInvalidOrderStatus() throws Exception {

        SQLException error = assertThrows(
                SQLException.class,
                () -> insertOrder(
                        customerId,
                        100L,
                        "INVALID_STATUS"
                )
        );

        assertEquals("23514", error.getSQLState());
    }

    // CRM-DB-07
    @Test
    void acceptsThreeServiceRequestTypes()
            throws Exception {

        assertEquals(1,
                insertRequest(
                        "BENEFIT_CONFIG", "TEST-B1"));

        assertEquals(1,
                insertRequest(
                        "REDEMPTION_REVERSAL", "TEST-R1"));

        assertEquals(1,
                insertRequest(
                        "TICKET_RENEWAL", "TEST-T1"));

        assertEquals(3L, scalar("""
                SELECT COUNT(*)
                FROM crm_service_requests
                WHERE target_id IN (
                    'TEST-B1',
                    'TEST-R1',
                    'TEST-T1'
                )
                AND status = 'PENDING'
                """));
    }

    // CRM-DB-08
    @Test
    void rejectsInvalidServiceRequestType()
            throws Exception {

        SQLException error = assertThrows(
                SQLException.class,
                () -> insertRequest(
                        "UNKNOWN_TYPE",
                        "TEST-INVALID"
                )
        );

        assertEquals("23514", error.getSQLState());
    }

    // CRM-DB-09
    @Test
    void rejectsDuplicatePendingRequest()
            throws Exception {

        insertRequest(
                "BENEFIT_CONFIG",
                "TEST-DUPLICATE"
        );

        SQLException error = assertThrows(
                SQLException.class,
                () -> insertRequest(
                        "BENEFIT_CONFIG",
                        "TEST-DUPLICATE"
                )
        );

        assertEquals("23505", error.getSQLState());
    }

    // CRM-DB-10
    @Test
    void acceptsIndividualPermission()
            throws Exception {

        assertEquals(1, execute("""
                INSERT INTO user_permissions
                (user_id, permission_code)
                VALUES (?, ?)
                """,
                operatorId,
                "crm:order:read"
        ));

        assertEquals(1L, scalar(
                "SELECT COUNT(*) FROM user_permissions "
                + "WHERE user_id = " + operatorId
                + " AND permission_code = 'crm:order:read'"
        ));
    }

    // CRM-DB-11
    @Test
    void rejectsDuplicateIndividualPermission()
            throws Exception {

        String sql = """
                INSERT INTO user_permissions
                (user_id, permission_code)
                VALUES (?, ?)
                """;

        execute(sql, operatorId, "crm:order:read");

        expectSqlError(
                "23505",
                sql,
                operatorId,
                "crm:order:read"
        );
    }

    // CRM-DB-12
    @Test
    void rejectsUnknownPermission()
            throws Exception {

        expectSqlError(
                "23503",
                """
                INSERT INTO user_permissions
                (user_id, permission_code)
                VALUES (?, ?)
                """,
                operatorId,
                "crm:unknown:test"
        );
    }

    // CRM-DB-13
    @Test
    void employeeHasDailyCrmPermissions()
            throws Exception {

        assertEquals(4L, scalar("""
                SELECT COUNT(*)
                FROM role_permissions
                WHERE role_code = 'EMPLOYEE'
                AND permission_code IN (
                    'crm:benefit:redeem',
                    'crm:benefit:correction:request',
                    'crm:followup:write',
                    'crm:activity:write'
                )
                """));

        assertEquals(0L, scalar("""
                SELECT COUNT(*)
                FROM role_permissions
                WHERE role_code = 'EMPLOYEE'
                AND permission_code IN (
                    'crm:customer:write',
                    'crm:membership:write',
                    'crm:owner:assign',
                    'crm:order:read',
                    'crm:offline-order:write',
                    'hr:contract:file:read'
                )
                """));
    }

    // CRM-DB-14
    @Test
    void founderHasSensitiveBusinessPermissions()
            throws Exception {

        assertEquals(4L, scalar("""
                SELECT COUNT(*)
                FROM role_permissions
                WHERE role_code = 'FOUNDER'
                AND permission_code IN (
                    'crm:membership:write',
                    'crm:owner:assign',
                    'crm:audit:read',
                    'hr:contract:file:read'
                )
                """));
    }

    // CRM-DB-15
    @Test
    void adminDoesNotReceiveNewCrmPermissions()
            throws Exception {

        assertEquals(0L, scalar("""
                SELECT COUNT(*)
                FROM role_permissions
                WHERE role_code = 'ADMIN'
                AND permission_code IN (
                    'crm:customer:create',
                    'crm:customer:write',
                    'crm:membership:write',
                    'crm:link:write',
                    'crm:owner:assign',
                    'crm:order:read',
                    'crm:offline-order:read',
                    'crm:offline-order:write',
                    'crm:benefit:redeem',
                    'crm:benefit:config:request',
                    'crm:benefit:correction:request',
                    'crm:ticket:renew:request',
                    'crm:followup:write',
                    'crm:activity:write',
                    'crm:audit:read',
                    'hr:contract:file:read'
                )
                """));
    }

    // CRM-DB-16
    @Test
    void membershipFieldsAreAvailable()
            throws Exception {

        assertEquals(2L, scalar("""
                SELECT COUNT(*)
                FROM information_schema.columns
                WHERE table_name = 'crm_customers'
                AND table_schema = 'public'
                AND column_name IN (
                    'member_status',
                    'member_joined_at'
                )
                """));
    }

    // CRM-DB-17
    @Test
    void auditFieldsAreAvailable()
            throws Exception {

        assertEquals(4L, scalar("""
                SELECT COUNT(*)
                FROM information_schema.columns
                WHERE table_name = 'operation_audits'
                AND table_schema = 'public'
                AND column_name IN (
                    'customer_id',
                    'source',
                    'before_data',
                    'after_data'
                )
                """));
    }

    // CRM-DB-18
    @Test
    void repeatedMigrationDoesNotReapplyChanges() {

        assertEquals(
                0,
                flyway.migrate().migrationsExecuted
        );
    }
}