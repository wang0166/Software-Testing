package com.pandora.log.service;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.YearMonth;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.common.PageQuery;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.CrmDtos.ActivityDto;
import com.pandora.log.dto.CrmDtos.BenefitDto;
import com.pandora.log.dto.CrmDtos.CreateActivityRequest;
import com.pandora.log.dto.CrmDtos.CreateCustomerRequest;
import com.pandora.log.dto.CrmDtos.CandidateDto;
import com.pandora.log.dto.CrmDtos.LinkSourceRequest;
import com.pandora.log.dto.CrmDtos.AssignOwnerRequest;
import com.pandora.log.dto.CrmDtos.CustomerDto;
import com.pandora.log.dto.CrmDtos.RevenueSummaryDto;
import com.pandora.log.dto.CrmDtos.UpdateActivityProgressRequest;
import com.pandora.log.dto.CrmDtos.UpdateActivityRequest;
import com.pandora.log.dto.CrmDtos.AuditEntryDto;
import com.pandora.log.dto.CrmDtos.MallOrderDto;
import com.pandora.log.dto.CrmDtos.TicketPassDto;
import com.pandora.log.dto.CrmDtos.TicketUseDto;
import com.pandora.log.dto.CrmDtos.BenefitRedemptionDto;
import com.pandora.log.dto.CrmDtos.RedeemBenefitRequest;
import com.pandora.log.security.CurrentUserContext;

@Service
public class CrmService {
    private static final Set<String> CATEGORIES = Set.of("PERSON", "COMPANY");
    private static final Set<String> ACTIVITY_KINDS =
            Set.of("MALL", "PERFORMANCE", "BANQUET", "VISIT", "SALON", "SERVICE", "OTHER");
    private static final Set<String> ACTIVITY_STATUSES =
            Set.of("PENDING", "IN_PROGRESS", "COMPLETED", "PLANNED", "CANCELLED");
    private static final String CUSTOMER_COLUMNS =
            "c.id,c.name,c.category,c.business,c.member_tier,c.member_expires_at,c.masked_contact," +
            "c.owner_id,o.real_name AS owner_name,c.department_id,c.team_id,c.remark," +
            "c.linked_mall_member_id,c.linked_ticket_card_id,c.sensitive," +
            "COALESCE(card.used_count,0) AS annual_used,COALESCE(card.total_count,0) AS annual_total ";

    private final JdbcTemplate jdbc;
    private final CurrentUserContext context;
    private final AuditTrail audit;

    public CrmService(JdbcTemplate jdbc, CurrentUserContext context, AuditTrail audit) {
        this.jdbc = jdbc;
        this.context = context;
        this.audit = audit;
    }

    public PageResult<CustomerDto> customers(String keyword, String category, String business,
            Integer page, Integer size) {
        CurrentUser user = require("crm:read");
        PageQuery pq = PageQuery.of(page, size);
        Scope scope = customerScope(user, "c");
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (c.name ILIKE ? OR CAST(c.id AS TEXT)=? OR c.remark ILIKE ? OR c.member_tier ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(keyword.trim());
            args.add(pattern);
            args.add(pattern);
        }
        if (category != null && !category.isBlank()) {
            String value = upper(category);
            if (!CATEGORIES.contains(value)) invalid("category 非法");
            where.append(" AND c.category=?");
            args.add(value);
        }
        if (business != null && !business.isBlank()) {
            String selected=business.trim();
            String code=businessCode(selected);
            where.append(code.equals(selected) ? " AND c.business=?" : " AND c.business IN (?,?)");
            args.add(selected);
            if (!code.equals(selected)) args.add(code);
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_customers c" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<CustomerDto> items = jdbc.query(
                "SELECT " + CUSTOMER_COLUMNS + customerJoins() + where +
                        " ORDER BY c.id DESC LIMIT ? OFFSET ?",
                customerMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    @Transactional
    public CustomerDto createCustomer(CreateCustomerRequest request) {
        CurrentUser user = require("crm:write");
        if (request == null) invalid("客户资料不能为空");
        String name = required(request.name(), 200, "客户名称");
        String category = upper(request.category());
        if (!CATEGORIES.contains(category)) invalid("category 非法");
        String business = required(request.business(), 64, "业务类型");
        String tier = optional(request.memberTier(), 64, "普通客户");
        String remark = optional(request.remark(), 1000, "");
        String maskedContact = optional(request.maskedContact(), 100, "");
        if (blank(request.linkedMallMemberId()) != null || blank(request.linkedTicketCardId()) != null)
            invalid("请通过核验候选列表关联业务来源");

        boolean mayAssign = "FOUNDER".equals(user.roleCode()) || user.hasPermission("crm:all:read");
        Long ownerId = mayAssign && request.ownerId() != null ? request.ownerId() : user.id();
        UserOrg owner = requireActiveUser(ownerId);
        Long departmentId = mayAssign && request.departmentId() != null
                ? request.departmentId() : owner.departmentId();
        Long teamId = mayAssign && request.teamId() != null ? request.teamId() : owner.teamId();
        validateOrganization(departmentId, teamId);
        boolean sensitive = Boolean.TRUE.equals(request.sensitive());
        if (sensitive && !user.hasPermission("crm:sensitive:read")) {
            throw new BusinessException(ErrorCode.FORBIDDEN);
        }
        Long id = jdbc.queryForObject(
                "INSERT INTO crm_customers(name,category,business,member_tier,member_expires_at," +
                        "masked_contact,owner_id,department_id,team_id,remark,linked_mall_member_id," +
                        "linked_ticket_card_id,sensitive) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?) RETURNING id",
                Long.class, name, category, business, tier, request.memberExpiresAt(), maskedContact,
                ownerId, departmentId, teamId, remark, blank(request.linkedMallMemberId()),
                blank(request.linkedTicketCardId()), sensitive);
        audit.success("新增客户", "CRM_CUSTOMER", id, AuditTrail.USER,
                "创建客户档案", List.of());
        history(id, user.id(), "CUSTOMER_CREATED", "创建客户档案");
        return requireVisibleCustomer(id, user);
    }

    @Transactional
    public CustomerDto updateCustomer(Long customerId, CreateCustomerRequest request) {
        CurrentUser user = require("crm:write");
        CustomerDto existing = requireVisibleCustomer(customerId, user);
        if (request == null) invalid("客户资料不能为空");
        String category = upper(request.category());
        if (!CATEGORIES.contains(category)) invalid("category 非法");
        String name = required(request.name(), 200, "客户名称");
        String business = required(request.business(), 64, "业务类型");
        String tier = optional(request.memberTier(), 64, "普通客户");
        String contact = optional(request.maskedContact(), 100, "");
        String remark = optional(request.remark(), 1000, "");
        if (!java.util.Objects.equals(blank(request.linkedMallMemberId()), existing.linkedMallMemberId()) ||
                !java.util.Objects.equals(blank(request.linkedTicketCardId()), existing.linkedTicketCardId()))
            invalid("请通过核验候选列表关联业务来源");
        boolean mayAssign = "FOUNDER".equals(user.roleCode()) || user.hasPermission("crm:all:read");
        Long ownerId = mayAssign && request.ownerId() != null ? request.ownerId() : existing.ownerId();
        requireActiveUser(ownerId);
        Long departmentId = mayAssign && request.departmentId() != null ? request.departmentId() : existing.departmentId();
        Long teamId = mayAssign && request.teamId() != null ? request.teamId() : existing.teamId();
        validateOrganization(departmentId, teamId);
        boolean sensitive = request.sensitive() == null ? existing.sensitive() : request.sensitive();
        if (sensitive && !user.hasPermission("crm:sensitive:read")) throw new BusinessException(ErrorCode.FORBIDDEN);
        jdbc.update("UPDATE crm_customers SET name=?,category=?,business=?,member_tier=?,member_expires_at=?," +
                        "masked_contact=?,remark=?,linked_mall_member_id=?,linked_ticket_card_id=?," +
                        "owner_id=?,department_id=?,team_id=?,sensitive=?,updated_at=now() WHERE id=?",
                name, category, business, tier, request.memberExpiresAt(), contact, remark,
                blank(request.linkedMallMemberId()), blank(request.linkedTicketCardId()), ownerId,
                departmentId, teamId, sensitive, customerId);
        audit.success("编辑客户", "CRM_CUSTOMER", customerId, AuditTrail.USER, "更新客户档案", List.of());
        history(customerId, user.id(), "CUSTOMER_UPDATED", "更新客户档案");
        return requireVisibleCustomer(customerId, user);
    }

    public PageResult<CandidateDto> candidates(Long customerId, String type, String keyword,
            Integer page, Integer size) {
        CurrentUser user = context.require();
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        String selected = upper(type);
        String search = "%" + (keyword == null ? "" : keyword.trim()) + "%";
        String from;
        String where;
        List<Object> args = new ArrayList<>();
        if ("OWNER".equals(selected)) {
            if (!user.hasPermission("crm:owner:assign")) throw new BusinessException(ErrorCode.FORBIDDEN);
            from = " FROM users u LEFT JOIN departments d ON d.id=u.department_id";
            where = " WHERE u.status='ACTIVE' AND u.role_code<>'ADMIN' " +
                    "AND (u.real_name ILIKE ? OR CAST(u.id AS TEXT) ILIKE ?)";
            args.add(search); args.add(search);
            if (!"FOUNDER".equals(user.roleCode()) && !user.hasPermission("crm:all:read")) {
                where += " AND u.department_id=?";
                args.add(customer.departmentId());
            }
            if ("TEAM_LEADER".equals(user.roleCode())) {
                where += " AND u.team_id=?";
                args.add(user.teamId());
            }
        } else if ("MALL".equals(selected) || "TICKET".equals(selected)) {
            if (!user.hasPermission("crm:link:write")) throw new BusinessException(ErrorCode.FORBIDDEN);
            String table = "MALL".equals(selected) ? "crm_mall_members" : "crm_ticket_passes";
            String key = "MALL".equals(selected) ? "member_id" : "card_id";
            String linked = "MALL".equals(selected) ? "linked_mall_member_id" : "linked_ticket_card_id";
            from = " FROM " + table + " s";
            where = " WHERE s.verified_customer_id=? AND s." + key + " ILIKE ? " +
                    "AND NOT EXISTS (SELECT 1 FROM crm_customers other WHERE other.id<>? " +
                    "AND other." + linked + "=s." + key + ")";
            args.add(customerId); args.add(search); args.add(customerId);
        } else {
            invalid("候选类型非法");
            return null;
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*)" + from + where, Long.class, args.toArray());
        List<Object> paged = new ArrayList<>(args);
        paged.add(pq.size()); paged.add(pq.offset());
        String select = "OWNER".equals(selected)
                ? "SELECT CAST(u.id AS TEXT) AS id,u.real_name AS label,COALESCE(d.name,'') AS detail"
                : "SELECT s." + ("MALL".equals(selected) ? "member_id" : "card_id") +
                  " AS id,s." + ("MALL".equals(selected) ? "member_id" : "card_id") +
                  " AS label,'已核验归属' AS detail";
        List<CandidateDto> items = jdbc.query(select + from + where + " ORDER BY id LIMIT ? OFFSET ?",
                (rs, i) -> new CandidateDto(rs.getString("id"), rs.getString("label"),
                        rs.getString("detail")), paged.toArray());
        return new PageResult<>(total, pq.page(), pq.size(), items);
    }

    @Transactional
    public CustomerDto linkSource(Long customerId, LinkSourceRequest request) {
        CurrentUser user = require("crm:link:write");
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        if (request == null) invalid("关联参数不能为空");
        String type = upper(request.type());
        String sourceId = required(request.sourceId(), 100, "来源编号");
        if (!Set.of("MALL", "TICKET").contains(type)) invalid("来源类型非法");
        String previous = "MALL".equals(type) ? customer.linkedMallMemberId() : customer.linkedTicketCardId();
        if (previous != null && !previous.isBlank() && !previous.equals(sourceId))
            throw new BusinessException(ErrorCode.DATA_CONFLICT);
        String table = "MALL".equals(type) ? "crm_mall_members" : "crm_ticket_passes";
        String key = "MALL".equals(type) ? "member_id" : "card_id";
        String linked = "MALL".equals(type) ? "linked_mall_member_id" : "linked_ticket_card_id";
        List<Long> verified = jdbc.queryForList("SELECT verified_customer_id FROM " + table +
                " WHERE " + key + "=? FOR UPDATE", Long.class, sourceId);
        if (verified.size() != 1 || !customerId.equals(verified.get(0)))
            invalid("来源不存在或未核验为该客户所有");
        if (Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM crm_customers " +
                "WHERE id<>? AND " + linked + "=?)", Boolean.class, customerId, sourceId)))
            throw new BusinessException(ErrorCode.DATA_CONFLICT);
        int changed = jdbc.update("UPDATE crm_customers SET " + linked + "=?,updated_at=now() " +
                "WHERE id=? AND (" + linked + " IS NULL OR " + linked + "=?)", sourceId, customerId, sourceId);
        if (changed != 1) throw new BusinessException(ErrorCode.DATA_CONFLICT);
        audit.success("关联业务来源", "CRM_CUSTOMER", customerId, AuditTrail.USER, type + " " + sourceId, List.of());
        history(customerId, user.id(), "SOURCE_LINKED", type + " " + sourceId);
        return requireVisibleCustomer(customerId, user);
    }

    @Transactional
    public CustomerDto assignOwner(Long customerId, AssignOwnerRequest request) {
        CurrentUser user = require("crm:owner:assign");
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        if (request == null || request.ownerId() == null) invalid("负责人不能为空");
        Long ownerId = request.ownerId();
        UserOrg owner = requireActiveUser(ownerId);
        if (!"FOUNDER".equals(user.roleCode()) && !user.hasPermission("crm:all:read") &&
                !java.util.Objects.equals(customer.departmentId(), owner.departmentId()))
            throw new BusinessException(ErrorCode.FORBIDDEN);
        jdbc.update("UPDATE crm_customers SET owner_id=?,department_id=?,team_id=?,updated_at=now() WHERE id=?",
                ownerId, owner.departmentId(), owner.teamId(), customerId);
        audit.success("分配客户负责人", "CRM_CUSTOMER", customerId, AuditTrail.USER,
                "负责人 " + ownerId, List.of());
        history(customerId, user.id(), "OWNER_ASSIGNED", "负责人 " + ownerId);
        return requireVisibleCustomer(customerId, user);
    }

    public PageResult<MallOrderDto> mallOrders(Long customerId, Integer page, Integer size) {
        CustomerDto customer = requireVisibleCustomer(customerId, require("crm:read"));
        PageQuery pq = PageQuery.of(page, size);
        String memberId = customer.linkedMallMemberId();
        if (memberId == null) return new PageResult<>(0, pq.page(), pq.size(), List.of());
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_orders WHERE member_id=?", Long.class, memberId);
        List<MallOrderDto> items = jdbc.query("SELECT id,order_number,product_summary,amount_fen,ordered_at,status " +
                        "FROM crm_mall_orders WHERE member_id=? ORDER BY ordered_at DESC,id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new MallOrderDto(rs.getString("order_number"), rs.getString("product_summary"),
                        rs.getLong("amount_fen"), rs.getObject("ordered_at", OffsetDateTime.class),
                        rs.getString("status"), rs.getLong("id"), customerId, rs.getString("order_number"),
                        rs.getString("product_summary"), rs.getObject("ordered_at", OffsetDateTime.class)),
                memberId, pq.size(), pq.offset());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public TicketPassDto ticketPass(Long customerId) {
        CustomerDto customer = requireVisibleCustomer(customerId, require("crm:read"));
        if (customer.linkedTicketCardId() == null) return null;
        List<TicketPassDto> cards = jdbc.query("SELECT card_id,tier,valid_from,valid_until,total_count,used_count " +
                        "FROM crm_ticket_passes WHERE card_id=?",
                (rs, i) -> new TicketPassDto(rs.getString(1), rs.getString(2),
                        rs.getObject(3, LocalDate.class), rs.getObject(4, LocalDate.class),
                        rs.getInt(5), rs.getInt(6), rs.getInt(5) - rs.getInt(6), List.of(),
                        rs.getString(1), rs.getString(1),
                        rs.getObject(4, LocalDate.class).isBefore(LocalDate.now()) ? "EXPIRED" : "ACTIVE",
                        List.of()),
                customer.linkedTicketCardId());
        if (cards.isEmpty()) return null;
        TicketPassDto card = cards.get(0);
        List<TicketUseDto> history = jdbc.query("SELECT id,event_name,used_at,activity_id " +
                        "FROM crm_ticket_pass_uses WHERE card_id=? ORDER BY used_at DESC,id DESC",
                (rs, i) -> new TicketUseDto(rs.getLong(1), rs.getString(2),
                        rs.getObject(3, OffsetDateTime.class), nullableLong(rs, "activity_id")), card.cardId());
        return new TicketPassDto(card.cardId(), card.tier(), card.validFrom(), card.validUntil(),
                card.totalCount(), card.usedCount(), card.remainingCount(), history,
                card.cardId(), card.cardId(), card.status(), history);
    }

    public PageResult<BenefitRedemptionDto> redemptions(Long customerId, Integer page, Integer size) {
        requireVisibleCustomer(customerId, require("crm:read"));
        PageQuery pq = PageQuery.of(page, size);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_benefit_redemptions WHERE customer_id=?",
                Long.class, customerId);
        List<BenefitRedemptionDto> items = jdbc.query("SELECT r.id,r.benefit_id,b.title,r.redeemed_at," +
                        "r.operator_id,u.real_name,r.activity_id,a.title AS activity_name,r.note,r.reversed_at," +
                        "r.activity_title " +
                        "FROM crm_benefit_redemptions r JOIN crm_benefits b ON b.id=r.benefit_id " +
                        "JOIN users u ON u.id=r.operator_id LEFT JOIN crm_activities a ON a.id=r.activity_id " +
                        "WHERE r.customer_id=? ORDER BY r.redeemed_at DESC,r.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new BenefitRedemptionDto(rs.getLong("id"), rs.getLong("benefit_id"),
                        rs.getString("title"), rs.getObject("redeemed_at", OffsetDateTime.class),
                        rs.getLong("operator_id"), rs.getString("real_name"),
                        nullableLong(rs, "activity_id"), rs.getString("activity_name"), rs.getString("note"),
                        rs.getObject("reversed_at") != null, rs.getString("title"),
                        rs.getString("activity_title") == null ? rs.getString("activity_name") :
                                rs.getString("activity_title")),
                customerId, pq.size(), pq.offset());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public List<BenefitDto> benefits(Long customerId) {
        CurrentUser user = require("crm:read");
        requireVisibleCustomer(customerId, user);
        return jdbc.query("SELECT id,customer_id,title,total_count,used_count,service_status " +
                        "FROM crm_benefits WHERE customer_id=? ORDER BY id",
                benefitMapper(), customerId);
    }

    @Transactional
    public BenefitDto redeem(Long benefitId, RedeemBenefitRequest request) {
        CurrentUser user = require("crm:benefit:redeem");
        List<BenefitRow> rows = jdbc.query(
                "SELECT id,customer_id,total_count,used_count,service_status FROM crm_benefits " +
                        "WHERE id=? FOR UPDATE",
                (rs, i) -> new BenefitRow(rs.getLong("id"), rs.getLong("customer_id"),
                        rs.getInt("total_count"), rs.getInt("used_count"), rs.getString("service_status")),
                benefitId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        BenefitRow row = rows.get(0);
        CustomerDto customer = requireVisibleCustomer(row.customerId(), user);
        if (row.used() >= row.total() || "CANCELLED".equals(row.status())) {
            throw new BusinessException(ErrorCode.CRM_BENEFIT_EXHAUSTED);
        }
        int used = row.used() + 1;
        String status = used >= row.total() ? "COMPLETED" : "IN_PROGRESS";
        Long activityId = request == null ? null : request.activityId();
        String note = optional(request == null ? null : request.note(), 1000, "");
        String activityTitle = optional(request == null ? null : request.activityTitle(), 200, "");
        if (activityId != null) {
            List<String> titles = jdbc.queryForList("SELECT title FROM crm_activities WHERE id=? AND customer_id=?",
                    String.class, activityId, row.customerId());
            if (titles.isEmpty()) invalid("活动不属于该客户");
            activityTitle = titles.get(0);
        }
        Boolean annualCard = jdbc.queryForObject("SELECT annual_card FROM crm_benefits WHERE id=?", Boolean.class, benefitId);
        if (Boolean.TRUE.equals(annualCard) && customer.linkedTicketCardId() != null) {
            int changed = jdbc.update("UPDATE crm_ticket_passes SET used_count=used_count+1 " +
                    "WHERE card_id=? AND used_count<total_count AND valid_from<=CURRENT_DATE " +
                    "AND valid_until>=CURRENT_DATE", customer.linkedTicketCardId());
            if (changed != 1) throw new BusinessException(ErrorCode.CRM_BENEFIT_EXHAUSTED);
        }
        jdbc.update("UPDATE crm_benefits SET used_count=?,service_status=?,updated_at=now() WHERE id=?",
                used, status, benefitId);
        Long redemptionId = jdbc.queryForObject("INSERT INTO crm_benefit_redemptions(" +
                        "benefit_id,customer_id,operator_id,activity_id,activity_title,note) " +
                        "VALUES (?,?,?,?,?,?) RETURNING id",
                Long.class, benefitId, row.customerId(), user.id(), activityId, activityTitle, note);
        if (Boolean.TRUE.equals(annualCard) && customer.linkedTicketCardId() != null) {
            jdbc.update("INSERT INTO crm_ticket_pass_uses(card_id,activity_id,event_name,redemption_id) " +
                    "VALUES (?,?,?,?)", customer.linkedTicketCardId(), activityId,
                    activityTitle.isEmpty() ? "年卡权益核销" : activityTitle, redemptionId);
        }
        audit.success("核销会员权益", "CRM_BENEFIT", benefitId, AuditTrail.USER,
                "权益核销成功", List.of());
        history(row.customerId(), user.id(), "BENEFIT_REDEEMED", "权益 #" + benefitId + " 核销 #" + redemptionId);
        return jdbc.queryForObject("SELECT id,customer_id,title,total_count,used_count,service_status " +
                "FROM crm_benefits WHERE id=?", benefitMapper(), benefitId);
    }

    public List<ActivityDto> activities(Long customerId) {
        CurrentUser user = require("crm:read");
        requireVisibleCustomer(customerId, user);
        return loadActivities("a.customer_id=?", new Object[] {customerId});
    }

    @Transactional
    public ActivityDto createActivity(CreateActivityRequest request) {
        CurrentUser user = require("crm:activity:write");
        if (request == null || request.customerId() == null || request.date() == null) {
            invalid("客户和活动日期不能为空");
        }
        requireVisibleCustomer(request.customerId(), user);
        String kind = upper(request.kind());
        String status = upper(request.status());
        if (!ACTIVITY_KINDS.contains(kind) || !ACTIVITY_STATUSES.contains(status)) {
            invalid("活动类型或状态非法");
        }
        String title = required(request.title(), 200, "活动标题");
        String note = optional(request.note(), 1000, "");
        long revenue = request.revenueAmountFen() == null ? 0 : request.revenueAmountFen();
        if (revenue < 0) invalid("营收金额不能为负数");
        LinkedHashSet<Long> participants = new LinkedHashSet<>(
                request.participantIds() == null ? List.of() : request.participantIds());
        if (!participants.isEmpty()) {
            String marks = String.join(",", Collections.nCopies(participants.size(), "?"));
            Long active = jdbc.queryForObject("SELECT COUNT(*) FROM users WHERE status='ACTIVE' AND id IN (" +
                    marks + ")", Long.class, participants.toArray());
            if (active == null || active != participants.size()) invalid("参与人员包含无效或停用账号");
        }
        Long id = jdbc.queryForObject(
                "INSERT INTO crm_activities(customer_id,kind,title,status,activity_date,owner_id,note,revenue_amount_fen) " +
                        "VALUES (?,?,?,?,?,?,?,?) RETURNING id",
                Long.class, request.customerId(), kind, title, status, request.date(),
                user.id(), note, revenue);
        for (Long participant : participants) {
            jdbc.update("INSERT INTO crm_activity_participants(activity_id,employee_id) VALUES (?,?)", id, participant);
        }
        audit.success("新增客户业务记录", "CRM_ACTIVITY", id, AuditTrail.USER,
                "创建业务活动", List.of());
        history(request.customerId(), user.id(), "ACTIVITY_CREATED", "业务记录 #" + id);
        return loadActivities("a.id=?", new Object[] {id}).get(0);
    }

    @Transactional
    public ActivityDto updateActivityProgress(Long activityId, UpdateActivityProgressRequest request) {
        CurrentUser user = require("crm:activity:write");
        if (request == null || !ACTIVITY_STATUSES.contains(upper(request.status()))) invalid("业务进度非法");
        List<Long> customers = jdbc.queryForList("SELECT customer_id FROM crm_activities WHERE id=?",
                Long.class, activityId);
        if (customers.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Long customerId = customers.get(0);
        requireVisibleCustomer(customerId, user);
        jdbc.update("UPDATE crm_activities SET status=?,note=?,updated_at=now() WHERE id=?",
                upper(request.status()), optional(request.note(), 1000, ""), activityId);
        history(customerId, user.id(), "ACTIVITY_PROGRESS", "业务记录 #" + activityId + " 更新为 " + upper(request.status()));
        return loadActivities("a.id=?", new Object[]{activityId}).get(0);
    }

    @Transactional
    public ActivityDto updateActivity(Long activityId, UpdateActivityRequest request) {
        CurrentUser user = require("crm:activity:write");
        if (request == null || request.customerId() == null || request.date() == null ||
                !ACTIVITY_STATUSES.contains(upper(request.status()))) invalid("业务记录字段非法");
        requireVisibleCustomer(request.customerId(), user);
        String title = required(request.title(), 200, "活动标题");
        String note = optional(request.note(), 1000, "");
        LinkedHashSet<Long> participants = new LinkedHashSet<>(
                request.participantIds() == null ? List.of() : request.participantIds());
        if (participants.contains(null)) invalid("参与人员非法");
        if (!participants.isEmpty()) {
            String marks = String.join(",", Collections.nCopies(participants.size(), "?"));
            Long active = jdbc.queryForObject("SELECT COUNT(*) FROM users WHERE status='ACTIVE' AND id IN (" +
                    marks + ")", Long.class, participants.toArray());
            if (active == null || active != participants.size()) invalid("参与人员包含无效或停用账号");
        }
        int changed = jdbc.update("UPDATE crm_activities SET title=?,activity_date=?,status=?,note=?," +
                        "updated_at=now() WHERE id=? AND customer_id=?", title, request.date(),
                upper(request.status()), note, activityId, request.customerId());
        if (changed != 1) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        jdbc.update("DELETE FROM crm_activity_participants WHERE activity_id=?", activityId);
        for (Long participant : participants) jdbc.update(
                "INSERT INTO crm_activity_participants(activity_id,employee_id) VALUES (?,?)",
                activityId, participant);
        history(request.customerId(), user.id(), "ACTIVITY_UPDATED", "业务记录 #" + activityId);
        return loadActivities("a.id=?", new Object[]{activityId}).get(0);
    }

    public PageResult<AuditEntryDto> customerAudit(Long customerId, Integer page, Integer size) {
        CurrentUser user = require("crm:audit:read");
        requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM operation_audits WHERE customer_id=?",
                Long.class, customerId);
        List<AuditEntryDto> items = jdbc.query("SELECT a.action,u.real_name,a.created_at,a.detail,a.source " +
                        "FROM operation_audits a LEFT JOIN users u ON u.id=a.operator_id " +
                        "WHERE a.customer_id=? ORDER BY a.created_at DESC,a.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new AuditEntryDto(rs.getString(1), rs.getString(2),
                        rs.getObject(3, OffsetDateTime.class), rs.getString(4), rs.getString(5)),
                customerId, pq.size(), pq.offset());
        return new PageResult<>(total, pq.page(), pq.size(), items);
    }

    public RevenueSummaryDto revenue(String month) {
        require("crm:revenue:read");
        YearMonth parsed;
        try {
            parsed = YearMonth.parse(month);
        } catch (DateTimeParseException | NullPointerException exception) {
            invalid("month 必须为 YYYY-MM");
            return null;
        }
        LocalDate from = parsed.atDay(1);
        LocalDate to = parsed.plusMonths(1).atDay(1);
        List<Map<String, Object>> rows = jdbc.queryForList(
                "SELECT kind,COALESCE(SUM(revenue_amount_fen),0) AS amount,COUNT(*) AS orders " +
                        "FROM crm_activities WHERE activity_date>=? AND activity_date<? AND status='COMPLETED' " +
                        "GROUP BY kind ORDER BY kind", from, to);
        Map<String, Long> byBusiness = new LinkedHashMap<>();
        long total = 0;
        long count = 0;
        for (Map<String, Object> row : rows) {
            long amount = ((Number) row.get("amount")).longValue();
            long orders = ((Number) row.get("orders")).longValue();
            byBusiness.put(String.valueOf(row.get("kind")), amount);
            total += amount;
            count += orders;
        }
        return new RevenueSummaryDto(parsed.toString(), total, count, byBusiness);
    }

    List<ActivityDto> loadActivities(String condition, Object[] args) {
        List<ActivityDto> base = jdbc.query(
                "SELECT a.id,a.customer_id,a.kind,a.title,a.status,a.activity_date,a.owner_id," +
                        "u.real_name AS owner_name,a.note FROM crm_activities a " +
                        "JOIN users u ON u.id=a.owner_id WHERE " + condition +
                        " ORDER BY a.activity_date DESC,a.id DESC",
                (rs, i) -> new ActivityDto(rs.getLong("id"), rs.getLong("customer_id"),
                        rs.getString("kind"), rs.getString("title"), rs.getString("status"),
                        rs.getObject("activity_date", LocalDate.class), rs.getString("owner_name"),
                        rs.getString("note"), List.of(), List.of()), args);
        List<ActivityDto> result = new ArrayList<>();
        for (ActivityDto activity : base) {
            List<Participant> people = jdbc.query(
                    "SELECT p.employee_id,u.real_name FROM crm_activity_participants p " +
                            "JOIN users u ON u.id=p.employee_id WHERE p.activity_id=? ORDER BY p.employee_id",
                    (rs, i) -> new Participant(rs.getLong(1), rs.getString(2)), activity.id());
            result.add(new ActivityDto(activity.id(), activity.customerId(), activity.kind(), activity.title(),
                    activity.status(), activity.date(), activity.ownerName(), activity.note(),
                    people.stream().map(Participant::id).toList(),
                    people.stream().map(Participant::name).toList()));
        }
        return result;
    }

    CustomerDto requireVisibleCustomer(Long id, CurrentUser user) {
        if (id == null) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Scope scope = customerScope(user, "c");
        List<Object> args = new ArrayList<>();
        args.add(id);
        args.addAll(scope.args());
        List<CustomerDto> rows = jdbc.query("SELECT " + CUSTOMER_COLUMNS + customerJoins() +
                " WHERE c.id=? AND " + scope.sql(), customerMapper(), args.toArray());
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return rows.get(0);
    }

    Scope customerScope(CurrentUser user, String alias) {
        List<String> conditions = new ArrayList<>();
        List<Object> args = new ArrayList<>();
        if (!user.hasPermission("crm:sensitive:read")) conditions.add(alias + ".sensitive=false");
        if (!"FOUNDER".equals(user.roleCode()) && !user.hasPermission("crm:all:read")) {
            switch (user.roleCode()) {
                case "DEPT_MANAGER" -> {
                    conditions.add(alias + ".department_id=?");
                    args.add(user.departmentId());
                }
                case "TEAM_LEADER" -> {
                    conditions.add(alias + ".team_id=?");
                    args.add(user.teamId());
                }
                default -> {
                    conditions.add(alias + ".owner_id=?");
                    args.add(user.id());
                }
            }
        }
        return new Scope(conditions.isEmpty() ? "TRUE" : String.join(" AND ", conditions), args);
    }

    private String customerJoins() {
        return "FROM crm_customers c JOIN users o ON o.id=c.owner_id " +
                "LEFT JOIN LATERAL (SELECT COALESCE(SUM(used_count),0)::int AS used_count," +
                "COALESCE(SUM(total_count),0)::int AS total_count FROM crm_benefits b " +
                "WHERE b.customer_id=c.id AND b.annual_card=true) card ON true";
    }

    private RowMapper<CustomerDto> customerMapper() {
        return (rs, i) -> new CustomerDto(rs.getLong("id"), rs.getString("name"),
                rs.getString("category"), rs.getString("business"), rs.getString("member_tier"),
                rs.getObject("member_expires_at", LocalDate.class), rs.getString("masked_contact"),
                rs.getString("owner_name"), rs.getString("remark"),
                rs.getString("linked_mall_member_id"), rs.getString("linked_ticket_card_id"),
                rs.getLong("owner_id"), nullableLong(rs, "department_id"), nullableLong(rs, "team_id"),
                rs.getInt("annual_used"), rs.getInt("annual_total"), rs.getBoolean("sensitive"));
    }

    private RowMapper<BenefitDto> benefitMapper() {
        return (rs, i) -> new BenefitDto(rs.getLong("id"), rs.getLong("customer_id"),
                rs.getString("title"), rs.getInt("total_count"), rs.getInt("used_count"),
                rs.getString("service_status"));
    }

    private CurrentUser require(String permission) {
        CurrentUser user = context.require();
        if (!user.hasPermission(permission)) throw new BusinessException(ErrorCode.FORBIDDEN);
        return user;
    }

    private UserOrg requireActiveUser(Long id) {
        List<UserOrg> rows = jdbc.query("SELECT department_id,team_id FROM users WHERE id=? AND status='ACTIVE'",
                (rs, i) -> new UserOrg(nullableLong(rs, "department_id"), nullableLong(rs, "team_id")), id);
        if (rows.isEmpty()) invalid("负责人不存在或已停用");
        return rows.get(0);
    }

    private void validateOrganization(Long departmentId, Long teamId) {
        if (teamId == null) {
            if (departmentId != null && !Boolean.TRUE.equals(jdbc.queryForObject(
                    "SELECT EXISTS(SELECT 1 FROM departments WHERE id=?)", Boolean.class, departmentId))) {
                invalid("归属部门不存在");
            }
            return;
        }
        if (departmentId == null || !Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS(SELECT 1 FROM teams WHERE id=? AND department_id=?)",
                Boolean.class, teamId, departmentId))) invalid("团队与部门不匹配");
    }

    private void validateLinks(String mallMemberId, String ticketCardId) {
        if (blank(mallMemberId) != null && !Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS(SELECT 1 FROM crm_mall_members WHERE member_id=?)", Boolean.class, blank(mallMemberId)))) {
            invalid("商城会员编号不存在");
        }
        if (blank(ticketCardId) != null && !Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS(SELECT 1 FROM crm_ticket_passes WHERE card_id=?)", Boolean.class, blank(ticketCardId)))) {
            invalid("演出年卡编号不存在");
        }
    }

    private void history(Long customerId, Long actorId, String action, String detail) {
        jdbc.update("INSERT INTO operation_audits(operator_id,action,object_type,object_id,detail,result,customer_id,source) " +
                "VALUES (?,?,'CRM_CUSTOMER',?,?,'SUCCESS',?,'MOBILE')",
                actorId, action, String.valueOf(customerId), detail, customerId);
    }

    private static Long nullableLong(java.sql.ResultSet rs, String column) throws java.sql.SQLException {
        return rs.getObject(column) == null ? null : rs.getLong(column);
    }

    private static String required(String value, int max, String label) {
        String clean = value == null ? "" : value.trim();
        if (clean.isEmpty() || clean.length() > max) invalid(label + "不能为空且长度不能超过 " + max);
        return clean;
    }

    private static String optional(String value, int max, String fallback) {
        String clean = value == null ? fallback : value.trim();
        if (clean.length() > max) invalid("字段长度不能超过 " + max);
        return clean;
    }

    private static String upper(String value) {
        return value == null ? "" : value.trim().toUpperCase();
    }

    private static String businessCode(String value) {
        return switch (value) {
            case "线上商城" -> "MALL";
            case "演出活动" -> "PERFORMANCE";
            case "高端私宴" -> "BANQUET";
            case "企业参访" -> "VISIT";
            case "线下沙龙" -> "SALON";
            case "会员服务" -> "SERVICE";
            case "其他业务" -> "OTHER";
            default -> value;
        };
    }

    private static String blank(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }

    private static void invalid(String message) {
        throw new BusinessException(ErrorCode.VALIDATION_FAILED, message);
    }

    record Scope(String sql, List<Object> args) {
    }
    private record UserOrg(Long departmentId, Long teamId) {
    }
    private record BenefitRow(Long id, Long customerId, int total, int used, String status) {
    }
    private record Participant(Long id, String name) {
    }
}
