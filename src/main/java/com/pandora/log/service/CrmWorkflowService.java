package com.pandora.log.service;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.Arrays;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.common.PageQuery;
import com.pandora.log.common.PageResult;
import com.pandora.log.security.CurrentUserContext;

@Service
public class CrmWorkflowService {
    private static final Set<String> TYPES = Set.of("BENEFIT_CONFIG", "REDEMPTION_REVERSAL", "TICKET_RENEWAL");
    private static final String ORDER_SQL = "SELECT o.*,u.real_name operator_name," +
            "v.real_name reviewer_name,c.name customer_name FROM crm_offline_orders o " +
            "JOIN users u ON u.id=o.operator_id LEFT JOIN users v ON v.id=o.reviewer_id " +
            "JOIN crm_customers c ON c.id=o.customer_id ";
    private static final String REQUEST_SQL = "SELECT r.*,u.real_name operator_name,v.real_name reviewer_name," +
            "c.name customer_name FROM crm_service_requests r JOIN users u ON u.id=r.operator_id " +
            "LEFT JOIN users v ON v.id=r.reviewer_id JOIN crm_customers c ON c.id=r.customer_id ";
    private final JdbcTemplate jdbc;
    private final CurrentUserContext context;
    private final CrmService crm;

    public CrmWorkflowService(JdbcTemplate jdbc, CurrentUserContext context, CrmService crm) {
        this.jdbc = jdbc;
        this.context = context;
        this.crm = crm;
    }

    public record OfflineOrderInput(String referenceNo, String summary, LocalDate date, Long amountFen, String note) {}
    public record OfflineOrderDto(Long id, String referenceNo, String summary, LocalDate date, long amountFen,
            String note, String status, Long operatorId, String operatorName, String customerName,
            long version, OffsetDateTime createdAt, String reviewerName, OffsetDateTime reviewedAt,
            String reviewNote) {}
    public record ServiceRequestInput(String type, String targetId, String reason) {}
    public record ServiceRequestDto(Long id, String type, String targetId, String reason, String status,
            Long operatorId, String operatorName, OffsetDateTime createdAt, String source,
            String reviewerName, OffsetDateTime reviewedAt, String reviewNote, String customerName, long version) {}
    public record ReviewInput(Long version, String decision, String reason, Integer quantity,
            String benefitName, LocalDate validUntil) {}
    public record ReviewView(Long id, String title, String customerName, String submitterName,
            OffsetDateTime submittedAt, String status, String type, Long amountFen, String orderNumber,
            long version, String reason, String targetId, String targetSummary, List<Map<String, String>> history,
            List<Map<String, String>> attachments) {}

    public PageResult<OfflineOrderDto> offlineOrders(Long customerId, Integer page, Integer size) {
        crm.requireVisibleCustomer(customerId, require("crm:offline-order:read"));
        PageQuery pq = PageQuery.of(page, size);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_offline_orders WHERE customer_id=?", Long.class, customerId);
        List<OfflineOrderDto> items = jdbc.query(ORDER_SQL + "WHERE o.customer_id=? " +
                "ORDER BY o.created_at DESC,o.id DESC LIMIT ? OFFSET ?", (rs, i) -> order(rs),
                customerId, pq.size(), pq.offset());
        return new PageResult<>(total, pq.page(), pq.size(), items);
    }

    @Transactional
    public OfflineOrderDto createOrder(Long customerId, OfflineOrderInput input) {
        CurrentUser user = require("crm:offline-order:write");
        crm.requireVisibleCustomer(customerId, user);
        validate(input);
        Long id = jdbc.queryForObject("INSERT INTO crm_offline_orders(customer_id,reference_no,summary," +
                "order_date,amount_fen,note,operator_id) VALUES (?,?,?,?,?,?,?) RETURNING id", Long.class,
                customerId, input.referenceNo().trim(), input.summary().trim(), input.date(), input.amountFen(),
                optional(input.note(), 200), user.id());
        history(customerId, user.id(), "OFFLINE_ORDER_CREATED", "线下订单 #" + id);
        return order(id);
    }

    @Transactional
    public OfflineOrderDto updateOrder(Long customerId, Long id, OfflineOrderInput input) {
        CurrentUser user = require("crm:offline-order:write");
        crm.requireVisibleCustomer(customerId, user);
        validate(input);
        int changed = jdbc.update("UPDATE crm_offline_orders SET reference_no=?,summary=?,order_date=?," +
                "amount_fen=?,note=?,updated_at=now(),version=version+1 WHERE id=? AND customer_id=? " +
                "AND status='PENDING' AND (operator_id=? OR ?)", input.referenceNo().trim(), input.summary().trim(),
                input.date(), input.amountFen(), optional(input.note(), 200), id, customerId, user.id(),
                user.hasPermission("crm:audit:read"));
        if (changed != 1) throw new BusinessException(ErrorCode.DATA_CONFLICT);
        history(customerId, user.id(), "OFFLINE_ORDER_UPDATED", "待审核线下订单 #" + id);
        return order(id);
    }

    public PageResult<ServiceRequestDto> serviceRequests(Long customerId, Integer page, Integer size) {
        CurrentUser user = context.require();
        crm.requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        String where = user.hasPermission("crm:audit:read") ? "r.customer_id=?" : "r.customer_id=? AND r.operator_id=?";
        Object[] args = user.hasPermission("crm:audit:read") ? new Object[]{customerId} : new Object[]{customerId, user.id()};
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_service_requests r WHERE " + where, Long.class, args);
        Object[] paged = Arrays.copyOf(args, args.length + 2);
        paged[args.length] = pq.size();
        paged[args.length + 1] = pq.offset();
        List<ServiceRequestDto> items = jdbc.query(REQUEST_SQL + "WHERE " + where +
                " ORDER BY r.created_at DESC,r.id DESC LIMIT ? OFFSET ?", (rs, i) -> request(rs), paged);
        return new PageResult<>(total, pq.page(), pq.size(), items);
    }

    @Transactional
    public ServiceRequestDto submitRequest(Long customerId, ServiceRequestInput input) {
        CurrentUser user = context.require();
        crm.requireVisibleCustomer(customerId, user);
        if (input == null || !TYPES.contains(input.type())) invalid("申请类型非法");
        String reason = required(input.reason(), 200, "申请说明");
        if (reason.length() < 4) invalid("申请说明至少 4 字");
        String target = input.targetId() == null ? "" : input.targetId().trim();
        if (target.length() > 100) invalid("目标编号过长");
        switch (input.type()) {
            case "BENEFIT_CONFIG" -> {
                requirePermission(user, "crm:benefit:config:request");
                if (!target.isEmpty()) requireOwned("crm_benefits", target, customerId);
            }
            case "REDEMPTION_REVERSAL" -> {
                requirePermission(user, "crm:benefit:correction:request");
                requireOwned("crm_benefit_redemptions", target, customerId);
                if (Boolean.TRUE.equals(jdbc.queryForObject("SELECT reversed_at IS NOT NULL FROM crm_benefit_redemptions WHERE id=?",
                        Boolean.class, Long.parseLong(target)))) throw new BusinessException(ErrorCode.DATA_CONFLICT);
            }
            case "TICKET_RENEWAL" -> {
                requirePermission(user, "crm:ticket:renew:request");
                if (!Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM crm_customers c " +
                        "JOIN crm_ticket_passes p ON p.card_id=c.linked_ticket_card_id WHERE c.id=? AND p.card_id=?)",
                        Boolean.class, customerId, target))) invalid("年卡不属于该客户");
            }
            default -> invalid("申请类型非法");
        }
        if (Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM crm_service_requests WHERE " +
                "customer_id=? AND type=? AND target_id=? AND status='PENDING')", Boolean.class,
                customerId, input.type(), target))) throw new BusinessException(ErrorCode.DATA_CONFLICT);
        Long id = jdbc.queryForObject("INSERT INTO crm_service_requests(customer_id,type,target_id,reason,operator_id) " +
                "VALUES (?,?,?,?,?) RETURNING id", Long.class, customerId, input.type(), target, reason, user.id());
        history(customerId, user.id(), "SERVICE_REQUEST_SUBMITTED", input.type() + " #" + id);
        return request(id);
    }

    @Transactional
    public OfflineOrderDto reviewOrder(Long id, ReviewInput input) {
        CurrentUser reviewer = require("crm:offline-order:review");
        validateReview(input);
        List<Long> customers = jdbc.queryForList("SELECT customer_id FROM crm_offline_orders WHERE id=? FOR UPDATE",
                Long.class, id);
        if (customers.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        crm.requireVisibleCustomer(customers.get(0), reviewer);
        OfflineOrderDto order = order(id);
        if (!"PENDING".equals(order.status()) || order.version() != input.version())
            throw new BusinessException(ErrorCode.DATA_CONFLICT);
        if (order.operatorId().equals(reviewer.id())) throw new BusinessException(ErrorCode.FORBIDDEN);
        jdbc.update("UPDATE crm_offline_orders SET status=?,reviewer_id=?,reviewed_at=now(),review_note=?," +
                "updated_at=now(),version=version+1 WHERE id=?", status(input), reviewer.id(),
                optional(input.reason(), 200), id);
        reviewHistory(customers.get(0), reviewer.id(), "OFFLINE_ORDER_REVIEWED", "线下订单 #" + id);
        return order(id);
    }

    @Transactional
    public ServiceRequestDto reviewRequest(Long id, ReviewInput input) {
        CurrentUser reviewer = require("crm:service:review");
        crm.requireAdminWeb(reviewer);
        validateReview(input);
        List<Long> customers = jdbc.queryForList("SELECT customer_id FROM crm_service_requests WHERE id=? FOR UPDATE",
                Long.class, id);
        if (customers.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Long customerId = customers.get(0);
        crm.requireVisibleCustomer(customerId, reviewer);
        ServiceRequestDto request = request(id);
        if (!"PENDING".equals(request.status()) || request.version() != input.version())
            throw new BusinessException(ErrorCode.DATA_CONFLICT);
        if (request.operatorId().equals(reviewer.id())) throw new BusinessException(ErrorCode.FORBIDDEN);
        if ("APPROVE".equals(input.decision())) apply(request, input, reviewer);
        jdbc.update("UPDATE crm_service_requests SET status=?,reviewer_id=?,reviewed_at=now(),review_note=?," +
                "completed_at=?,updated_at=now(),version=version+1 WHERE id=?", status(input), reviewer.id(),
                optional(input.reason(), 200), "APPROVE".equals(input.decision()) ? OffsetDateTime.now() : null, id);
        reviewHistory(customerId, reviewer.id(), "SERVICE_REQUEST_REVIEWED", request.type() + " #" + id);
        return request(id);
    }

    private void apply(ServiceRequestDto request, ReviewInput input, CurrentUser reviewer) {
        Long customerId = jdbc.queryForObject("SELECT customer_id FROM crm_service_requests WHERE id=?",
                Long.class, request.id());
        switch (request.type()) {
            case "BENEFIT_CONFIG" -> {
                if (input.quantity() == null || input.quantity() <= 0 || input.quantity() > 10000)
                    invalid("请填写正整数权益次数");
                if (request.targetId().isEmpty()) {
                    String name = required(input.benefitName(), 200, "权益名称");
                    jdbc.update("INSERT INTO crm_benefits(customer_id,title,total_count) VALUES (?,?,?)",
                            customerId, name, input.quantity());
                } else {
                    int changed = jdbc.update("UPDATE crm_benefits SET total_count=total_count+?," +
                            "service_status='IN_PROGRESS',updated_at=now() WHERE id=? AND customer_id=?",
                            input.quantity(), Long.parseLong(request.targetId()), customerId);
                    if (changed != 1) throw new BusinessException(ErrorCode.DATA_CONFLICT);
                    jdbc.update("UPDATE crm_ticket_passes p SET total_count=p.total_count+? FROM " +
                            "crm_customers c JOIN crm_benefits b ON b.customer_id=c.id " +
                            "WHERE c.id=? AND b.id=? AND b.annual_card=true AND c.linked_ticket_card_id=p.card_id",
                            input.quantity(), customerId, Long.parseLong(request.targetId()));
                }
            }
            case "REDEMPTION_REVERSAL" -> {
                Long redemptionId = Long.parseLong(request.targetId());
                List<long[]> rows = jdbc.query("SELECT r.benefit_id,b.annual_card FROM crm_benefit_redemptions r " +
                        "JOIN crm_benefits b ON b.id=r.benefit_id WHERE r.id=? AND r.customer_id=? " +
                        "AND r.reversed_at IS NULL FOR UPDATE OF r,b", (rs, i) ->
                        new long[]{rs.getLong(1), rs.getBoolean(2) ? 1 : 0}, redemptionId, customerId);
                if (rows.isEmpty()) throw new BusinessException(ErrorCode.DATA_CONFLICT);
                long[] row = rows.get(0);
                if (jdbc.update("UPDATE crm_benefits SET used_count=used_count-1," +
                        "service_status='IN_PROGRESS',updated_at=now() WHERE id=? AND used_count>0", row[0]) != 1)
                    throw new BusinessException(ErrorCode.DATA_CONFLICT);
                if (row[1] == 1) {
                    if (jdbc.update("UPDATE crm_ticket_passes p SET used_count=used_count-1 FROM crm_customers c " +
                            "WHERE c.id=? AND c.linked_ticket_card_id=p.card_id AND p.used_count>0", customerId) != 1)
                        throw new BusinessException(ErrorCode.DATA_CONFLICT);
                    jdbc.update("DELETE FROM crm_ticket_pass_uses WHERE redemption_id=?", redemptionId);
                }
                jdbc.update("UPDATE crm_benefit_redemptions SET reversed_at=now(),reversed_by=?," +
                        "reversal_reason=?,reversal_request_id=? WHERE id=?", reviewer.id(),
                        required(input.reason(), 200, "纠错原因"), request.id(), redemptionId);
            }
            case "TICKET_RENEWAL" -> {
                if (input.validUntil() == null) invalid("请填写续期后的到期日");
                int changed = jdbc.update("UPDATE crm_ticket_passes p SET valid_until=? FROM crm_customers c " +
                        "WHERE c.id=? AND c.linked_ticket_card_id=p.card_id AND p.card_id=? " +
                        "AND p.valid_until<?", input.validUntil(), customerId, request.targetId(), input.validUntil());
                if (changed != 1) throw new BusinessException(ErrorCode.DATA_CONFLICT);
            }
            default -> invalid("申请类型非法");
        }
    }

    public PageResult<ReviewView> reviewList(boolean orders, String status, String type, String keyword,
            Integer page, Integer size) {
        CurrentUser user = require(orders ? "crm:offline-order:review" : "crm:service:review");
        if (status != null && !status.isBlank() && !Set.of("PENDING", "APPROVED", "REJECTED").contains(status))
            invalid("状态非法");
        if (type != null && !type.isBlank() && (orders || !TYPES.contains(type))) invalid("类型非法");
        if (keyword != null && keyword.length() > 80) invalid("关键词过长");
        CrmService.Scope scope = crm.customerScope(user, "c");
        String table = orders ? "crm_offline_orders" : "crm_service_requests";
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (status != null && !status.isBlank()) { where.append(" AND r.status=?"); args.add(status); }
        if (!orders && type != null && !type.isBlank()) { where.append(" AND r.type=?"); args.add(type); }
        if (keyword != null && !keyword.isBlank()) {
            where.append(orders ? " AND (c.name ILIKE ? OR r.reference_no ILIKE ? OR r.summary ILIKE ?)" :
                    " AND (c.name ILIKE ? OR r.target_id ILIKE ? OR r.reason ILIKE ?)");
            String match = "%" + keyword.trim() + "%";
            args.add(match); args.add(match); args.add(match);
        }
        String from = " FROM " + table + " r JOIN crm_customers c ON c.id=r.customer_id";
        Long total = jdbc.queryForObject("SELECT COUNT(*)" + from + where, Long.class, args.toArray());
        PageQuery pq = PageQuery.of(page, size);
        args.add(pq.size()); args.add(pq.offset());
        List<Long> ids = jdbc.query("SELECT r.id" + from + where +
                " ORDER BY r.created_at DESC,r.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> rs.getLong(1), args.toArray());
        return new PageResult<>(total, pq.page(), pq.size(), ids.stream()
                .map(id -> orders ? orderView(order(id)) : requestView(request(id))).toList());
    }

    public ReviewView reviewDetail(boolean orders, Long id) {
        CurrentUser user = require(orders ? "crm:offline-order:review" : "crm:service:review");
        String table = orders ? "crm_offline_orders" : "crm_service_requests";
        List<Long> customers = jdbc.queryForList("SELECT customer_id FROM " + table + " WHERE id=?",
                Long.class, id);
        if (customers.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        crm.requireVisibleCustomer(customers.get(0), user);
        return orders ? orderView(order(id)) : requestView(request(id));
    }

    private static ReviewView orderView(OfflineOrderDto value) {
        return new ReviewView(value.id(), value.summary(), value.customerName(), value.operatorName(),
                value.createdAt(), value.status(), null, value.amountFen(), value.referenceNo(),
                value.version(), value.note(), null, value.summary(),
                reviewHistory("提交线下订单", value.operatorName(), value.createdAt(), value.note(),
                        value.status(), value.reviewerName(), value.reviewedAt(), value.reviewNote()), List.of());
    }
    private static ReviewView requestView(ServiceRequestDto value) {
        String title = switch (value.type()) {
            case "BENEFIT_CONFIG" -> "权益配置申请";
            case "REDEMPTION_REVERSAL" -> "核销纠错申请";
            default -> "年卡续期申请";
        };
        String target = value.targetId().isEmpty() ? "新增权益配置" : value.targetId();
        return new ReviewView(value.id(), title, value.customerName(), value.operatorName(),
                value.createdAt(), value.status(), value.type(), null, null, value.version(),
                value.reason(), value.targetId(), target,
                reviewHistory("提交服务申请", value.operatorName(), value.createdAt(), value.reason(),
                        value.status(), value.reviewerName(), value.reviewedAt(), value.reviewNote()), List.of());
    }
    private static List<Map<String, String>> reviewHistory(String action, String submitter,
            OffsetDateTime submittedAt, String note, String status, String reviewer,
            OffsetDateTime reviewedAt, String reviewNote) {
        List<Map<String, String>> history = new ArrayList<>();
        history.add(Map.of("action", action, "operatorName", submitter,
                "at", submittedAt.toString(), "note", note == null ? "" : note, "source", "APP"));
        if (reviewer != null && reviewedAt != null) history.add(Map.of(
                "action", "APPROVED".equals(status) ? "审核通过" : "审核驳回",
                "operatorName", reviewer, "at", reviewedAt.toString(),
                "note", reviewNote == null ? "" : reviewNote, "source", "WEB"));
        return history;
    }

    private static void validateReview(ReviewInput input) {
        if (input == null || input.version() == null || input.version() < 0 || input.decision() == null ||
                !Set.of("APPROVE", "REJECT").contains(input.decision())) invalid("审核参数非法");
        if ("REJECT".equals(input.decision())) required(input.reason(), 200, "驳回原因");
        optional(input.reason(), 200);
    }
    private static String status(ReviewInput input) {
        return "APPROVE".equals(input.decision()) ? "APPROVED" : "REJECTED";
    }
    private void reviewHistory(Long customerId, Long actorId, String action, String detail) {
        jdbc.update("INSERT INTO operation_audits(operator_id,action,object_type,object_id,detail,result,customer_id,source) " +
                "VALUES (?,?,'CRM_CUSTOMER',?,?,'SUCCESS',?,'ADMIN')",
                actorId, action, String.valueOf(customerId), detail, customerId);
    }

    private OfflineOrderDto order(Long id) {
        return jdbc.queryForObject(ORDER_SQL + "WHERE o.id=?", (rs, i) -> order(rs), id);
    }
    private ServiceRequestDto request(Long id) {
        return jdbc.queryForObject(REQUEST_SQL + "WHERE r.id=?", (rs, i) -> request(rs), id);
    }
    private static OfflineOrderDto order(ResultSet rs) throws SQLException {
        return new OfflineOrderDto(rs.getLong("id"), rs.getString("reference_no"), rs.getString("summary"),
                rs.getObject("order_date", LocalDate.class), rs.getLong("amount_fen"), rs.getString("note"),
                rs.getString("status"), rs.getLong("operator_id"), rs.getString("operator_name"),
                rs.getString("customer_name"), rs.getLong("version"),
                rs.getObject("created_at", OffsetDateTime.class), rs.getString("reviewer_name"),
                rs.getObject("reviewed_at", OffsetDateTime.class), rs.getString("review_note"));
    }
    private static ServiceRequestDto request(ResultSet rs) throws SQLException {
        return new ServiceRequestDto(rs.getLong("id"), rs.getString("type"), rs.getString("target_id"),
                rs.getString("reason"), rs.getString("status"), rs.getLong("operator_id"),
                rs.getString("operator_name"), rs.getObject("created_at", OffsetDateTime.class),
                rs.getString("source"), rs.getString("reviewer_name"),
                rs.getObject("reviewed_at", OffsetDateTime.class), rs.getString("review_note"),
                rs.getString("customer_name"), rs.getLong("version"));
    }
    private void requireOwned(String table, String target, Long customerId) {
        Long id;
        try { id = Long.parseLong(target); }
        catch (NumberFormatException exception) { invalid("目标编号非法"); return; }
        if (id <= 0 || !Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM " + table +
                " WHERE id=? AND customer_id=?)", Boolean.class, id, customerId))) invalid("目标记录不属于该客户");
    }
    private static void validate(OfflineOrderInput input) {
        if (input == null || input.date() == null || input.amountFen() == null || input.amountFen() <= 0)
            invalid("订单日期或金额非法");
        required(input.referenceNo(), 100, "单据编号");
        required(input.summary(), 500, "商品摘要");
        optional(input.note(), 200);
    }
    private void history(Long customerId, Long actorId, String action, String detail) {
        jdbc.update("INSERT INTO operation_audits(operator_id,action,object_type,object_id,detail,result,customer_id,source) " +
                "VALUES (?,?,'CRM_CUSTOMER',?,?,'SUCCESS',?,'MOBILE')",
                actorId, action, String.valueOf(customerId), detail, customerId);
    }
    private CurrentUser require(String permission) {
        CurrentUser user = context.require();
        requirePermission(user, permission);
        return user;
    }
    private static void requirePermission(CurrentUser user, String permission) {
        if (!user.hasPermission(permission)) throw new BusinessException(ErrorCode.FORBIDDEN);
    }
    private static String optional(String value, int max) {
        String clean = value == null ? "" : value.trim();
        if (clean.length() > max) invalid("字段过长");
        return clean;
    }
    private static String required(String value, int max, String label) {
        String clean = optional(value, max);
        if (clean.isEmpty()) invalid(label + "不能为空");
        return clean;
    }
    private static void invalid(String message) { throw new BusinessException(ErrorCode.VALIDATION_FAILED, message); }
}
