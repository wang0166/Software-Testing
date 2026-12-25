package com.pandora.log;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.pandora.log.support.EmbeddedPostgresSupport;

/**
 * 创始人统一分配客户、管理端维护商城订单与权益、员工资料修改走审批这三条新规则的契约验证。
 */
@SpringBootTest
@AutoConfigureMockMvc
class CrmFounderAssignmentTest extends EmbeddedPostgresSupport {
    private static final String URL = createDatabase("pandora_crm_founder_test");
    private static final String PASSWORD = "founder-pass-123";
    private static final ZoneId ZONE = ZoneId.of("Asia/Shanghai");
    private static final List<String> TEMPLATE_HEADER = List.of("序号", "用户名称", "会员到期日", "会员备注",
            "会员权益已省金额", "活动参与次数", "未中奖次数", "订单编号", "收货人", "手机号", "收货地址",
            "交易单号", "快递公司", "快递单号", "商品信息", "订单金额", "实付金额", "订单状态", "下单时间", "支付状态");

    @DynamicPropertySource
    static void database(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", () -> URL);
        registry.add("spring.datasource.username", () -> "postgres");
        registry.add("spring.datasource.password", () -> "");
        registry.add("app.jwt.secret", () -> "pandora-crm-founder-test-key-0123456789");
        registry.add("app.admin.init-password", () -> "");
        registry.add("app.log-deadline-job.enabled", () -> "false");
    }

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired JdbcTemplate jdbc;
    @Autowired PasswordEncoder passwords;

    private final LocalDate today = LocalDate.now(ZONE);
    private long founderId, adminId, managerId, employeeId;
    private String founder, admin, manager, employee;

    @BeforeEach void fixtures() throws Exception {
        jdbc.execute("TRUNCATE companies,users RESTART IDENTITY CASCADE");
        jdbc.execute("TRUNCATE operation_audits RESTART IDENTITY");
        long company = jdbc.queryForObject("INSERT INTO companies(name) VALUES ('创始人公司') RETURNING id", Long.class);
        long department = jdbc.queryForObject(
                "INSERT INTO departments(name,company_id) VALUES ('客户部',?) RETURNING id", Long.class, company);
        long team = jdbc.queryForObject(
                "INSERT INTO teams(name,department_id) VALUES ('一组',?) RETURNING id", Long.class, department);
        founderId = user("boss", "FOUNDER", null, null);
        adminId = user("admin", "ADMIN", null, null);
        managerId = user("manager", "DEPT_MANAGER", department, null);
        employeeId = user("member", "EMPLOYEE", department, team);
        founder = login("boss").path("accessToken").asText();
        admin = login("admin").path("accessToken").asText();
        manager = login("manager").path("accessToken").asText();
        employee = login("member").path("accessToken").asText();
    }

    @Test void nonFoundersOnlySeeCustomersTheFounderAssignedToThem() throws Exception {
        long customerId = createCustomer(founder, "林溪", List.of(managerId), false);

        // 未获分配的员工与管理员都看不到全量客户，也不能按名称搜索或读详情
        assertThat(ok(get("/api/crm/customers"), admin, null).path("total").asLong()).isZero();
        assertThat(ok(get("/api/crm/customers").param("keyword", "林溪"), employee, null).path("total").asLong()).isZero();
        response(get("/api/crm/customers/" + customerId), employee, null, 404);
        assertThat(ok(get("/api/crm/customers"), manager, null).path("total").asLong()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers"), founder, null).path("total").asLong()).isEqualTo(1);

        // 历史分工没有分配人凭据，不视为创始人明确分配
        jdbc.update("INSERT INTO crm_customer_owners(customer_id,employee_id,sort_order,assigned_by) " +
                "VALUES (?,?,1,NULL)", customerId, employeeId);
        assertThat(ok(get("/api/crm/customers"), employee, null).path("total").asLong()).isZero();

        // 创始人重新分配后员工可见，原负责人范围同步收回
        ok(put("/api/crm/customers/" + customerId + "/owner"), founder, Map.of("ownerIds", List.of(employeeId)));
        assertThat(ok(get("/api/crm/customers"), employee, null).path("total").asLong()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers/" + customerId), employee, null).path("name").asText())
                .isEqualTo("林溪");
        assertThat(ok(get("/api/crm/customers"), manager, null).path("total").asLong()).isZero();
        response(get("/api/crm/customers/" + customerId + "/mall-orders"), manager, null, 404);

        // 敏感客户对缺少敏感权限的员工整体不可见
        jdbc.update("UPDATE crm_customers SET sensitive=true WHERE id=?", customerId);
        assertThat(ok(get("/api/crm/customers"), employee, null).path("total").asLong()).isZero();
        assertThat(ok(get("/api/crm/customers"), founder, null).path("total").asLong()).isEqualTo(1);

        // 统计与客户审计按同一授权范围过滤
        jdbc.update("INSERT INTO crm_activities(customer_id,kind,title,status,activity_date,owner_id," +
                        "revenue_amount_fen) VALUES (?,'SERVICE','服务收入','COMPLETED','2026-12-05',?,10000)",
                customerId, employeeId);
        assertThat(ok(get("/api/crm/revenue/summary").param("month", "2026-12"), founder, null)
                .path("totalAmountFen").asLong()).isEqualTo(10000);
        assertThat(ok(get("/api/crm/revenue/summary").param("month", "2026-12"), admin, null)
                .path("totalAmountFen").asLong()).isZero();
        assertThat(ok(get("/api/crm/customer-audits"), admin, null).path("total").asLong()).isZero();
        assertThat(ok(get("/api/crm/customer-audits"), founder, null).path("total").asLong()).isPositive();
    }

    @Test void onlyFounderWritesCustomerDataAndOnlyAdminWebMaintainsBenefits() throws Exception {
        long customerId = createCustomer(founder, "林溪", List.of(adminId, managerId), false);
        Map<String, Object> edit = Map.of("name", "林溪", "category", "PERSON", "business", "PERFORMANCE");
        Map<String, Object> created = Map.of("name", "新客户", "category", "PERSON", "business", "SERVICE");

        response(put("/api/crm/customers/" + customerId), manager, edit, 403);
        response(post("/api/crm/customers"), manager, created, 403);
        response(post("/api/crm/customers"), admin, created, 403);
        response(put("/api/crm/customers/" + customerId + "/owner"), manager,
                Map.of("ownerIds", List.of(employeeId)), 403);
        response(put("/api/crm/customers/" + customerId + "/owner"), admin,
                Map.of("ownerIds", List.of(employeeId)), 403);
        response(post("/api/crm/customers/" + customerId + "/contacts"), manager, Map.of(
                "name", "张经理", "position", "采购", "phone", "13800000000", "email", "",
                "note", "", "isPrimary", true, "status", "ACTIVE"), 403);

        // 会员权益只允许管理端维护，移动端核销一律拒绝
        Map<String, Object> benefit = Map.of("title", "年卡服务", "total", 2, "serviceStatus", "PENDING");
        response(post("/api/crm/customers/" + customerId + "/benefits"), admin, benefit, 403);
        long benefitId = ok(post("/api/crm/customers/" + customerId + "/benefits")
                .header("X-Client-Source", "WEB"), admin, benefit).path("id").asLong();
        response(post("/api/crm/benefits/" + benefitId + "/redeem"), employee, Map.of(), 403);
        response(post("/api/crm/benefits/" + benefitId + "/redeem"), manager, Map.of(), 403);
        response(post("/api/crm/benefits/" + benefitId + "/redeem"), admin, Map.of(), 403);
        assertThat(ok(post("/api/crm/benefits/" + benefitId + "/redeem")
                .header("X-Client-Source", "WEB"), admin, Map.of()).path("used").asInt()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers/" + customerId + "/benefits"), manager, null).size()).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM crm_benefit_redemptions", Long.class)).isEqualTo(1L);
    }

    @Test void employeeProfileChangeNeedsFounderReviewAndStaleBaseIsRejected() throws Exception {
        long customerId = createCustomer(founder, "林溪", List.of(employeeId), false);
        String path = "/api/crm/customers/" + customerId;

        JsonNode submitted = ok(post(path + "/change-requests"), employee,
                Map.of("name", "林溪文化", "business", "SERVICE", "remark", "员工提交的备注"));
        long requestId = submitted.path("id").asLong();
        assertThat(submitted.path("status").asText()).isEqualTo("PENDING");
        assertThat(submitted.path("applicantId").asLong()).isEqualTo(employeeId);
        assertThat(jdbc.queryForObject("SELECT name FROM crm_customers WHERE id=?", String.class, customerId))
                .isEqualTo("林溪");
        response(get("/api/crm/change-requests"), employee, null, 403);
        response(get("/api/crm/change-requests"), manager, null, 403);
        assertThat(ok(get("/api/crm/change-requests").param("status", "PENDING"), founder, null)
                .path("total").asLong()).isEqualTo(1);

        // 创始人已直接改动资料，旧申请的快照失效，审批必须冲突而不是覆盖
        ok(put(path), founder, Map.of("name", "林溪", "category", "PERSON",
                "business", "PERFORMANCE", "remark", "创始人直接修改"));
        response(post("/api/crm/change-requests/" + requestId + "/review"), founder,
                Map.of("decision", "APPROVE", "reason", "按旧快照通过"), 409);
        assertThat(jdbc.queryForObject("SELECT status FROM crm_customer_change_requests WHERE id=?",
                String.class, requestId)).isEqualTo("PENDING");

        long fresh = ok(post(path + "/change-requests"), employee,
                Map.of("name", "林溪文化", "business", "SERVICE", "remark", "员工提交的备注")).path("id").asLong();
        response(post("/api/crm/change-requests/" + fresh + "/review"), employee,
                Map.of("decision", "APPROVE", "reason", "自行审批"), 403);
        assertThat(ok(post("/api/crm/change-requests/" + fresh + "/review"), founder,
                Map.of("decision", "APPROVE", "reason", "资料无误")).path("status").asText()).isEqualTo("APPROVED");
        JsonNode saved = ok(get(path), founder, null);
        assertThat(saved.path("name").asText()).isEqualTo("林溪文化");
        assertThat(saved.path("business").asText()).isEqualTo("SERVICE");
        assertThat(saved.path("remark").asText()).isEqualTo("员工提交的备注");
        response(post("/api/crm/change-requests/" + fresh + "/review"), founder,
                Map.of("decision", "APPROVE", "reason", "重复审批"), 409);

        // 看不到的客户不能提交修改申请
        response(post("/api/crm/customers/" + customerId + "/change-requests"), admin,
                Map.of("name", "越权", "business", "SERVICE", "remark", "越权"), 404);
    }

    @Test void remindersCoverOverdueTodayAndNextThreeDaysOnly() throws Exception {
        long customerId = createCustomer(founder, "林溪", List.of(employeeId), false);
        long overdue = followUp(customerId, employeeId, "PENDING", today.minusDays(5));
        long dueToday = followUp(customerId, employeeId, "PENDING", today);
        long inThreeDays = followUp(customerId, employeeId, "IN_PROGRESS", today.plusDays(3));
        followUp(customerId, employeeId, "PENDING", today.plusDays(4));
        followUp(customerId, employeeId, "COMPLETED", today.minusDays(1));
        followUp(customerId, employeeId, "CANCELLED", today.minusDays(2));
        followUpWithoutPlan(customerId, employeeId);

        JsonNode items = ok(get("/api/crm/follow-ups/reminders"), employee, null).path("items");
        assertThat(items.size()).isEqualTo(3);
        assertThat(items.get(0).path("activityId").asLong()).isEqualTo(overdue);
        assertThat(items.get(1).path("activityId").asLong()).isEqualTo(dueToday);
        assertThat(items.get(2).path("activityId").asLong()).isEqualTo(inThreeDays);
        assertThat(items.get(0).path("dueDate").asText()).isEqualTo(today.minusDays(5).toString());
        assertThat(items.get(1).path("nextPlan").asText()).isEqualTo("电话回访");

        assertThat(ok(get("/api/crm/follow-ups/reminders").param("days", "7"), employee, null)
                .path("items").size()).isEqualTo(4);
        response(get("/api/crm/follow-ups/reminders").param("days", "5"), employee, null, 400);
        // 未获分配的客户不进入他的提醒
        assertThat(ok(get("/api/crm/follow-ups/reminders"), manager, null).path("items").size()).isZero();
        assertThat(ok(get("/api/crm/follow-ups/reminders").param("scope", "authorized"), founder, null)
                .path("items").size()).isEqualTo(3);
        // 跟进任务只落在客户活动表，不额外生成每日事项待办
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM daily_items", Long.class)).isZero();
    }

    @Test void mallImportLinksOrdersByMemberNoteAndStaysReadOnlyForMobile() throws Exception {
        long linxi = createCustomer(founder, "林溪", List.of(adminId), false);
        long zhouning = createCustomer(founder, "周宁", List.of(adminId), false);
        createCustomer(founder, "许禾", List.of(adminId), false);
        createCustomer(founder, "许禾", List.of(adminId), false);

        byte[] file = xlsx(TEMPLATE_HEADER, List.of(
                orderRow("1", "QA001", "周宁", "林溪", "周宁"),
                orderRow("2", "QA002", "周宁", "周宁", "林溪"),
                orderRow("3", "QA003", "商城小号", " 林溪 ", "代收人"),
                orderRow("4", "QA004", "林溪", "", "林溪"),
                orderRow("5", "QA005", "周宁", "唐遥", "周宁"),
                orderRow("6", "QA006", "林溪", "许禾", "林溪"),
                orderRow("7", "QA007", "林溪", "林溪代收", "林溪")));
        JsonNode batch = upload(admin, "验收订单.xlsx", file);
        long batchId = batch.path("id").asLong();
        long version = batch.path("version").asLong();
        assertThat(batch.path("status").asText()).isEqualTo("PREVIEW");
        assertThat(batch.path("total").asInt()).isEqualTo(7);
        assertThat(batch.path("ready").asInt()).isEqualTo(3);
        assertThat(batch.path("unmatched").asInt()).isEqualTo(4);
        assertThat(batch.path("duplicate").asInt()).isZero();
        assertThat(batch.path("invalid").asInt()).isZero();
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_orders", Long.class)).isZero();

        // 普通预览与 READY 查询的行标识保持一致
        JsonNode allRows = ok(get("/api/crm/mall-imports/" + batchId + "/rows").header("X-Client-Source", "WEB").param("page", "1")
                .param("size", "20"), admin, null);
        assertThat(allRows.path("total").asInt()).isEqualTo(7);
        JsonNode readyRows = ok(get("/api/crm/mall-imports/" + batchId + "/rows").header("X-Client-Source", "WEB").param("status", "READY"),
                admin, null);
        assertThat(readyRows.path("total").asInt()).isEqualTo(3);
        Map<String, JsonNode> ready = indexByOrder(readyRows.path("items"));
        assertThat(ready.get("QA001").path("id").asLong())
                .isEqualTo(rowByOrder(allRows.path("items"), "QA001").path("id").asLong());
        assertThat(ready.get("QA001").path("customerId").asLong()).isEqualTo(linxi);
        assertThat(ready.get("QA001").path("customerName").asText()).isEqualTo("林溪");
        assertThat(ready.get("QA001").path("memberName").asText()).isEqualTo("周宁");
        assertThat(ready.get("QA001").path("matchType").asText()).isEqualTo("MEMBER_NOTE");
        assertThat(ready.get("QA002").path("customerId").asLong()).isEqualTo(zhouning);
        assertThat(ready.get("QA003").path("customerId").asLong()).isEqualTo(linxi);
        assertThat(ready.get("QA003").path("memberNote").asText()).isEqualTo(" 林溪 ");
        JsonNode unmatched = ok(get("/api/crm/mall-imports/" + batchId + "/rows").header("X-Client-Source", "WEB").param("status", "UNMATCHED"),
                admin, null);
        assertThat(unmatched.path("total").asInt()).isEqualTo(4);
        for (JsonNode row : unmatched.path("items")) {
            assertThat(row.path("customerId").isNull()).isTrue();
            assertThat(row.path("matchType").asText()).isEqualTo("NONE");
        }

        JsonNode committed = ok(post("/api/crm/mall-imports/" + batchId + "/commit").header("X-Client-Source", "WEB"), admin,
                Map.of("version", version));
        assertThat(committed.path("status").asText()).isEqualTo("COMMITTED");
        assertThat(committed.path("imported").asInt()).isEqualTo(3);
        assertThat(committed.path("ready").asInt()).isEqualTo(3);
        assertThat(committed.path("total").asInt()).isEqualTo(7);

        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_orders", Long.class)).isEqualTo(3L);
        assertThat(jdbc.queryForObject("SELECT customer_id FROM crm_mall_orders WHERE order_number='QA001'",
                Long.class)).isEqualTo(linxi);
        assertThat(jdbc.queryForObject("SELECT customer_id FROM crm_mall_orders WHERE order_number='QA002'",
                Long.class)).isEqualTo(zhouning);
        assertThat(jdbc.queryForObject("SELECT customer_id FROM crm_mall_orders WHERE order_number='QA003'",
                Long.class)).isEqualTo(linxi);
        assertThat(jdbc.queryForList("SELECT order_number FROM crm_mall_orders ORDER BY order_number",
                String.class)).containsExactly("QA001", "QA002", "QA003");
        Map<String, Object> raw = jdbc.queryForMap("SELECT user_name,member_note,amount_fen,paid_amount_fen," +
                "member_expires_on,recipient_name,import_batch_id FROM crm_mall_orders WHERE order_number='QA001'");
        assertThat(raw.get("user_name")).isEqualTo("周宁");
        assertThat(raw.get("member_note")).isEqualTo("林溪");
        assertThat(((Number) raw.get("amount_fen")).longValue()).isEqualTo(10000L);
        assertThat(((Number) raw.get("paid_amount_fen")).longValue()).isEqualTo(8000L);
        assertThat(raw.get("member_expires_on").toString()).isEqualTo("2027-12-31");
        assertThat(raw.get("recipient_name")).isEqualTo("周宁");
        assertThat(((Number) raw.get("import_batch_id")).longValue()).isEqualTo(batchId);

        // 两份档案与全局列表口径一致
        JsonNode linxiOrders = ok(get("/api/crm/customers/" + linxi + "/mall-orders"), founder, null);
        assertThat(linxiOrders.path("total").asInt()).isEqualTo(2);
        assertThat(indexByOrder(linxiOrders.path("items")).keySet()).containsExactlyInAnyOrder("QA001", "QA003");
        assertThat(ok(get("/api/crm/customers/" + zhouning + "/mall-orders"), founder, null)
                .path("items").get(0).path("memberNote").asText()).isEqualTo("周宁");
        JsonNode globalOrders = ok(get("/api/crm/mall-orders"), admin, null);
        assertThat(globalOrders.path("total").asLong()).isEqualTo(3);
        JsonNode globalRow = indexByOrder(globalOrders.path("items")).get("QA003");
        assertThat(globalRow.path("customerName").asText()).isEqualTo("林溪");
        assertThat(globalRow.path("memberNote").asText()).isEqualTo(" 林溪 ");

        // 重复提交与重复上传都不产生新订单
        response(post("/api/crm/mall-imports/" + batchId + "/commit").header("X-Client-Source", "WEB"), admin, Map.of("version", version), 409);
        JsonNode again = upload(admin, "验收订单.xlsx", file);
        assertThat(again.path("ready").asInt()).isZero();
        assertThat(again.path("duplicate").asInt()).isEqualTo(3);
        assertThat(again.path("unmatched").asInt()).isEqualTo(4);
        response(post("/api/crm/mall-imports/" + again.path("id").asLong() + "/commit").header("X-Client-Source", "WEB"), admin,
                Map.of("version", again.path("version").asLong()), 409);
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_orders", Long.class)).isEqualTo(3L);
    }

    private long createCustomer(String token, String name, List<Long> ownerIds, boolean sensitive)
            throws Exception {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("name", name);
        body.put("category", "PERSON");
        body.put("business", "PERFORMANCE");
        body.put("ownerIds", ownerIds);
        if (sensitive) body.put("sensitive", true);
        return ok(post("/api/crm/customers"), token, body).path("id").asLong();
    }

    private long followUp(long customerId, long ownerId, String status, LocalDate due) {
        return jdbc.queryForObject("INSERT INTO crm_activities(customer_id,kind,title,status,activity_date," +
                        "owner_id,next_plan,next_follow_up_date) VALUES (?,'FOLLOW_UP',?,?,?,?,'电话回访',?) " +
                        "RETURNING id",
                Long.class, customerId, "跟进" + due, status, due, ownerId, due);
    }

    private long followUpWithoutPlan(long customerId, long ownerId) {
        return jdbc.queryForObject("INSERT INTO crm_activities(customer_id,kind,title,status,activity_date," +
                        "owner_id,next_plan) VALUES (?,'FOLLOW_UP','未排期','PENDING',?,?,'') RETURNING id",
                Long.class, customerId, today, ownerId);
    }

    private Map<String, JsonNode> indexByOrder(JsonNode items) {
        Map<String, JsonNode> index = new LinkedHashMap<>();
        for (JsonNode item : items) index.put(item.path("orderNumber").asText(), item);
        return index;
    }

    private JsonNode rowByOrder(JsonNode items, String orderNumber) {
        return indexByOrder(items).get(orderNumber);
    }

    private List<String> orderRow(String serial, String orderNumber, String userName, String memberNote,
            String recipient) {
        return List.of(serial, userName, "2027-12-31", memberNote, "50.00", "3", "1", orderNumber,
                recipient, "13800000000", "上海市测试路 1 号", "TX-" + orderNumber, "顺丰速运",
                "SF" + orderNumber, "测试商品", "100.00", "80.00", "已完成", "2026-12-20 10:00:00", "已支付");
    }

    private JsonNode upload(String token, String fileName, byte[] content) throws Exception {
        MockHttpServletRequestBuilder request = multipart("/api/crm/mall-imports")
                .file(new MockMultipartFile("file", fileName,
                        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", content))
                .header("X-Client-Source", "WEB");
        return response(request, token, null, 200).path("data");
    }

    private byte[] xlsx(List<String> header, List<List<String>> rows) throws Exception {
        StringBuilder sheet = new StringBuilder("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
                .append("<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">")
                .append("<sheetData>");
        int number = 1;
        sheet.append(rowXml(number++, header));
        for (List<String> row : rows) sheet.append(rowXml(number++, row));
        sheet.append("</sheetData></worksheet>");
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(out)) {
            zip.putNextEntry(new ZipEntry("xl/worksheets/sheet1.xml"));
            zip.write(sheet.toString().getBytes(StandardCharsets.UTF_8));
            zip.closeEntry();
        }
        return out.toByteArray();
    }

    private String rowXml(int number, List<String> cells) {
        StringBuilder xml = new StringBuilder("<row r=\"").append(number).append("\">");
        for (int i = 0; i < cells.size(); i++) {
            String value = cells.get(i);
            if (value == null || value.isEmpty()) continue;
            xml.append("<c r=\"").append(column(i)).append(number).append("\" t=\"str\"><v>")
                    .append(value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))
                    .append("</v></c>");
        }
        return xml.append("</row>").toString();
    }

    private static String column(int index) {
        StringBuilder letters = new StringBuilder();
        int current = index + 1;
        while (current > 0) {
            int remainder = (current - 1) % 26;
            letters.insert(0, (char) ('A' + remainder));
            current = (current - 1) / 26;
        }
        return letters.toString();
    }

    private long user(String name, String role, Long department, Long team) {
        return jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code,department_id," +
                        "team_id) VALUES (?,?,?,?,?,?) RETURNING id",
                Long.class, name, passwords.encode(PASSWORD), name, role, department, team);
    }

    private JsonNode login(String name) throws Exception {
        return ok(post("/api/auth/login"), null, Map.of("username", name, "password", PASSWORD));
    }

    private JsonNode ok(MockHttpServletRequestBuilder request, String token, Object body) throws Exception {
        return response(request, token, body, 200).path("data");
    }

    private JsonNode response(MockHttpServletRequestBuilder request, String token, Object body, int expected)
            throws Exception {
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (body != null) {
            request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        }
        var result = mvc.perform(request).andReturn();
        assertThat(result.getResponse().getStatus()).as("HTTP 状态").isEqualTo(expected);
        JsonNode value = json.readTree(result.getResponse().getContentAsString(StandardCharsets.UTF_8));
        assertThat(value.has("code") && value.path("code").isIntegralNumber()).isTrue();
        return value;
    }
}
