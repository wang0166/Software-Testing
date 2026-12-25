package com.pandora.log.service;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.YearMonth;
import java.time.ZoneOffset;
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
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.common.PageQuery;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.AdminDtos.AuditChangeDto;
import com.pandora.log.dto.CrmDtos.ActivityDto;
import com.pandora.log.dto.CrmDtos.ChangeDecision;
import com.pandora.log.dto.CrmDtos.ChangeRequestDto;
import com.pandora.log.dto.CrmDtos.ProfileChange;
import com.pandora.log.dto.CrmDtos.MemberFields;
import com.pandora.log.dto.CrmDtos.OrderFields;
import com.pandora.log.dto.CrmDtos.BenefitDto;
import com.pandora.log.dto.CrmDtos.BenefitRequest;
import com.pandora.log.dto.CrmDtos.CreateActivityRequest;
import com.pandora.log.dto.CrmDtos.CreateCustomerRequest;
import com.pandora.log.dto.CrmDtos.CandidateDto;
import com.pandora.log.dto.CrmDtos.ContactDto;
import com.pandora.log.dto.CrmDtos.ContactListDto;
import com.pandora.log.dto.CrmDtos.ContactRequest;
import com.pandora.log.dto.CrmDtos.LinkSourceRequest;
import com.pandora.log.dto.CrmDtos.AssignOwnerRequest;
import com.pandora.log.dto.CrmDtos.CustomerAuditDto;
import com.pandora.log.dto.CrmDtos.CustomerDto;
import com.pandora.log.dto.CrmDtos.DuplicateCheckRequest;
import com.pandora.log.dto.CrmDtos.DuplicateCheckResult;
import com.pandora.log.dto.CrmDtos.DuplicateCustomerRef;
import com.pandora.log.dto.CrmDtos.DuplicateHitDto;
import com.pandora.log.dto.CrmDtos.FollowUpReminderDto;
import com.pandora.log.dto.CrmDtos.FollowUpReminderList;
import com.pandora.log.dto.CrmDtos.OwnerOptionDto;
import com.pandora.log.dto.CrmDtos.RevenueSummaryDto;
import com.pandora.log.dto.CrmDtos.UpdateActivityProgressRequest;
import com.pandora.log.dto.CrmDtos.UpdateActivityRequest;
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
            Set.of("MALL", "PERFORMANCE", "BANQUET", "VISIT", "SALON", "SERVICE", "OTHER", "FOLLOW_UP");
    private static final Set<String> ACTIVITY_STATUSES =
            Set.of("PENDING", "IN_PROGRESS", "COMPLETED", "PLANNED", "CANCELLED");
    private static final Set<String> MEMBER_STATUSES =
            Set.of("ACTIVE", "EXPIRED", "INACTIVE", "DISABLED");
    private static final Set<String> BENEFIT_STATUSES =
            Set.of("PENDING", "IN_PROGRESS", "COMPLETED", "CANCELLED");
    private static final Set<String> CONTACT_STATUSES = Set.of("ACTIVE", "INACTIVE");
    private static final Set<String> AUDIT_SOURCES = Set.of("MOBILE", "APP", "WEB", "SYSTEM");
    private static final Set<Integer> FOLLOW_UP_DAYS = Set.of(7, 30, 90);
    private static final String FOLLOW_UP = "FOLLOW_UP";
    private static final String CLIENT_SOURCE_HEADER = "X-Client-Source";
    static final String ORDER_DETAILS = "o.user_name,o.member_note,o.saved_amount_fen,o.activity_count," +
            "o.non_winning_count,o.member_expires_on,o.recipient_name,o.recipient_phone,o.recipient_address," +
            "o.transaction_number,o.courier_company,o.tracking_number";

    static MemberFields memberFields(ResultSet rs) throws SQLException {
        return new MemberFields(rs.getString("user_name"), rs.getString("member_note"),
                nullableLong(rs, "saved_amount_fen"), rs.getObject("activity_count", Integer.class),
                rs.getObject("non_winning_count", Integer.class));
    }

    static OrderFields orderFields(ResultSet rs, boolean sensitive) throws SQLException {
        return new OrderFields(memberFields(rs), rs.getObject("member_expires_on", LocalDate.class),
                sensitive ? rs.getString("recipient_name") : null, sensitive ? rs.getString("recipient_phone") : null,
                sensitive ? rs.getString("recipient_address") : null, sensitive ? rs.getString("transaction_number") : null,
                rs.getString("courier_company"), sensitive ? rs.getString("tracking_number") : null);
    }

    private static final String CUSTOMER_COLUMNS =
            "c.id,c.name,c.category,c.business,c.member_tier,CASE WHEN snapshot.id IS NOT NULL THEN snapshot.member_expires_on ELSE COALESCE(m.member_expires_on,c.member_expires_at) END AS member_expires_at,c.masked_contact," +
            "CASE WHEN snapshot.id IS NULL THEN m.user_name ELSE snapshot.user_name END AS user_name," +
            "CASE WHEN snapshot.id IS NULL THEN m.member_note ELSE snapshot.member_note END AS member_note," +
            "CASE WHEN snapshot.id IS NULL THEN m.saved_amount_fen ELSE snapshot.saved_amount_fen END AS saved_amount_fen," +
            "CASE WHEN snapshot.id IS NULL THEN m.activity_count ELSE snapshot.activity_count END AS activity_count," +
            "CASE WHEN snapshot.id IS NULL THEN m.non_winning_count ELSE snapshot.non_winning_count END AS non_winning_count," +
            "c.owner_id,o.real_name AS owner_name,c.department_id,c.team_id,c.remark," +
            "c.linked_mall_member_id,c.linked_ticket_card_id,c.sensitive,c.business_credit_code," +
            "c.member_status,c.member_joined_at,fu.last_follow_up_at,ow.owner_ids,ow.owner_names," +
            "COALESCE(card.used_count,0) AS annual_used,COALESCE(card.total_count,0) AS annual_total ";
    private static final String CUSTOMER_JOINS = "FROM crm_customers c JOIN users o ON o.id=c.owner_id " +
            "LEFT JOIN crm_mall_members m ON m.member_id=c.linked_mall_member_id " +
            "LEFT JOIN LATERAL (SELECT o1.* FROM crm_mall_orders o1 WHERE o1.customer_id=c.id AND " +
            "o1.import_batch_id IS NOT NULL ORDER BY o1.ordered_at DESC,o1.id DESC LIMIT 1) snapshot ON true " +
            "LEFT JOIN LATERAL (SELECT COALESCE(SUM(used_count),0)::int AS used_count," +
            "COALESCE(SUM(total_count),0)::int AS total_count FROM crm_benefits b " +
            "WHERE b.customer_id=c.id AND b.annual_card=true) card ON true " +
            "LEFT JOIN LATERAL (SELECT MAX(a.activity_date) AS last_follow_up_at FROM crm_activities a " +
            "WHERE a.customer_id=c.id AND a.kind='" + FOLLOW_UP + "') fu ON true " +
            "LEFT JOIN LATERAL (SELECT array_agg(co.employee_id::text ORDER BY co.sort_order,co.employee_id) " +
            "AS owner_ids,array_agg(u2.real_name ORDER BY co.sort_order,co.employee_id) AS owner_names " +
            "FROM crm_customer_owners co JOIN users u2 ON u2.id=co.employee_id " +
            "WHERE co.customer_id=c.id) ow ON true ";

    private final JdbcTemplate jdbc;
    private final CurrentUserContext context;
    private final AuditTrail audit;
    private final ObjectMapper json;

    public CrmService(JdbcTemplate jdbc, CurrentUserContext context, AuditTrail audit, ObjectMapper json) {
        this.jdbc = jdbc;
        this.context = context;
        this.audit = audit;
        this.json = json;
    }

    public PageResult<CustomerDto> customers(String keyword, String category, String business,
            String memberTier, String ownerId, String memberStatus, Integer followedWithinDays,
            Boolean withoutFollowUp, Integer page, Integer size) {
        CurrentUser user = require("crm:read");
        PageQuery pq = PageQuery.of(page, size);
        Scope scope = customerScope(user, "c");
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (c.name ILIKE ? OR CAST(c.id AS TEXT)=? OR c.remark ILIKE ? " +
                    "OR c.member_tier ILIKE ? OR c.business_credit_code ILIKE ? OR (CASE WHEN snapshot.id IS NULL THEN m.user_name ELSE snapshot.user_name END) ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(keyword.trim());
            args.add(pattern);
            args.add(pattern);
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
            String selected = business.trim();
            String code = businessCode(selected);
            where.append(code.equals(selected) ? " AND c.business=?" : " AND c.business IN (?,?)");
            args.add(selected);
            if (!code.equals(selected)) args.add(code);
        }
        if (memberTier != null && !memberTier.isBlank()) {
            where.append(" AND c.member_tier=?");
            args.add(memberTier.trim());
        }
        if (memberStatus != null && !memberStatus.isBlank()) {
            String value = upper(memberStatus);
            if (!MEMBER_STATUSES.contains(value)) invalid("memberStatus 非法");
            where.append(" AND c.member_status=?");
            args.add(value);
        }
        if (ownerId != null && !ownerId.isBlank()) {
            Long owner = parseId(ownerId, "ownerId");
            where.append(" AND (c.owner_id=? OR EXISTS(SELECT 1 FROM crm_customer_owners co " +
                    "WHERE co.customer_id=c.id AND co.employee_id=?))");
            args.add(owner);
            args.add(owner);
        }
        if (followedWithinDays != null) {
            if (!FOLLOW_UP_DAYS.contains(followedWithinDays)) invalid("followedWithinDays 仅支持 7、30、90");
            where.append(" AND fu.last_follow_up_at >= CURRENT_DATE - ?::int AND fu.last_follow_up_at<=CURRENT_DATE");
            args.add(followedWithinDays);
        }
        if (Boolean.TRUE.equals(withoutFollowUp)) {
            where.append(" AND fu.last_follow_up_at IS NULL");
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM (SELECT c.id " + CUSTOMER_JOINS +
                where + ") t", Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<CustomerDto> items = jdbc.query("SELECT " + CUSTOMER_COLUMNS + CUSTOMER_JOINS + where +
                " ORDER BY c.id DESC LIMIT ? OFFSET ?", customerMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    @Transactional
    public CustomerDto createCustomer(CreateCustomerRequest request) {
        CurrentUser user = founder("crm:write");
        if (request == null) invalid("客户资料不能为空");
        String name = required(request.name(), 200, "客户名称");
        String category = request.category() == null ? "PERSON" : upper(request.category());
        if (!CATEGORIES.contains(category)) invalid("category 非法");
        String business = request.business() == null ? "OTHER" : required(request.business(), 64, "业务类型");
        String tier = optional(request.memberTier(), 64, "普通客户");
        String remark = optional(request.remark(), 1000, "");
        String maskedContact = optional(request.maskedContact(), 100, "");
        String creditCode = creditCode(request.businessCreditCode());
        if (blank(request.linkedMallMemberId()) != null || blank(request.linkedTicketCardId()) != null)
            invalid("请通过核验候选列表关联业务来源");
        requireNoDuplicate(user, name, request.duplicateCheckPhone(), creditCode,
                request.duplicateOverrideReason());


        List<Long> owners = request.ownerIds() != null && !request.ownerIds().isEmpty()
                ? request.ownerIds()
                : List.of(request.ownerId() != null ? request.ownerId() : user.id());
        List<Long> ownerIds = validateOwners(owners);
        Long ownerId = ownerIds.get(0);
        UserOrg owner = requireActiveUser(ownerId);
        Long departmentId = request.departmentId() != null
                ? request.departmentId() : owner.departmentId();
        Long teamId = request.teamId() != null ? request.teamId() : owner.teamId();
        validateOrganization(departmentId, teamId);
        boolean sensitive = Boolean.TRUE.equals(request.sensitive());
        if (sensitive && !user.hasPermission("crm:sensitive:read")) {
            throw new BusinessException(ErrorCode.FORBIDDEN);
        }
        Long id = jdbc.queryForObject(
                "INSERT INTO crm_customers(name,category,business,member_tier,member_expires_at," +
                        "masked_contact,owner_id,department_id,team_id,remark,linked_mall_member_id," +
                        "linked_ticket_card_id,sensitive,business_credit_code) " +
                        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?) RETURNING id",
                Long.class, name, category, business, tier, request.memberExpiresAt(), maskedContact,
                ownerId, departmentId, teamId, remark, blank(request.linkedMallMemberId()),
                blank(request.linkedTicketCardId()), sensitive, creditCode);
        saveOwners(id, ownerIds);
        String override = blank(request.duplicateOverrideReason());
        audit.success("新增客户", "CRM_CUSTOMER", id, AuditTrail.USER, "创建客户档案", List.of());
        history(id, user.id(), "CUSTOMER_CREATED", override == null ? "创建客户档案"
                : "创建客户档案，查重覆盖理由：" + override, List.of());
        return requireVisibleCustomer(id, user);
    }

    @Transactional
    public CustomerDto updateCustomer(Long customerId, CreateCustomerRequest request) {
        CurrentUser user = founder("crm:write");
        CustomerDto existing = requireVisibleCustomer(customerId, user);
        if (request == null) invalid("客户资料不能为空");
        String category = request.category() == null ? existing.category() : upper(request.category());
        if (!CATEGORIES.contains(category)) invalid("category 非法");
        String name = required(request.name(), 200, "客户名称");
        String business = request.business() == null ? existing.business() : required(request.business(), 64, "业务类型");
        String tier = optional(request.memberTier(), 64, existing.memberTier());
        String contact = optional(request.maskedContact(), 100, existing.maskedContact());
        String remark = optional(request.remark(), 1000, existing.remark());
        String creditCode = request.businessCreditCode() == null
                ? existing.businessCreditCode() : creditCode(request.businessCreditCode());
        if (request.linkedMallMemberId() != null && !java.util.Objects.equals(blank(request.linkedMallMemberId()), existing.linkedMallMemberId()) ||
                request.linkedTicketCardId() != null && !java.util.Objects.equals(blank(request.linkedTicketCardId()), existing.linkedTicketCardId()))
            invalid("请通过核验候选列表关联业务来源");

        Long ownerId = request.ownerId() != null ? request.ownerId() : existing.ownerId();
        requireActiveUser(ownerId);
        Long departmentId = request.departmentId() != null ? request.departmentId() : existing.departmentId();
        Long teamId = request.teamId() != null ? request.teamId() : existing.teamId();
        validateOrganization(departmentId, teamId);
        boolean sensitive = request.sensitive() == null ? existing.sensitive() : request.sensitive();
        if (sensitive && !user.hasPermission("crm:sensitive:read")) throw new BusinessException(ErrorCode.FORBIDDEN);
        jdbc.update("UPDATE crm_customers SET name=?,category=?,business=?,member_tier=?,member_expires_at=COALESCE(?,member_expires_at)," +
                        "masked_contact=?,remark=?,linked_mall_member_id=?,linked_ticket_card_id=?," +
                        "owner_id=?,department_id=?,team_id=?,sensitive=?,business_credit_code=?,updated_at=now() WHERE id=?",
                name, category, business, tier, request.memberExpiresAt(), contact, remark,
                existing.linkedMallMemberId(), existing.linkedTicketCardId(), ownerId,
                departmentId, teamId, sensitive, creditCode, customerId);
        if (!java.util.Objects.equals(ownerId, existing.ownerId())) {
            jdbc.update("DELETE FROM crm_customer_owners WHERE customer_id=?", customerId);
            saveOwners(customerId, List.of(ownerId));
        }
        List<AuditChangeDto> changes = new ArrayList<>();
        addChange(changes, "name", existing.name(), name);
        addChange(changes, "business", existing.business(), business);
        addChange(changes, "memberTier", existing.memberTier(), tier);
        addChange(changes, "remark", existing.remark(), remark);
        addChange(changes, "businessCreditCode", existing.businessCreditCode(), creditCode);
        audit.success("编辑客户", "CRM_CUSTOMER", customerId, AuditTrail.USER, "更新客户档案", changes);
        history(customerId, user.id(), "CUSTOMER_UPDATED", "更新客户档案", changes);
        return requireVisibleCustomer(customerId, user);
    }

    private static final RowMapper<ChangeRequestDto> CHANGE_MAPPER = (rs, i) -> new ChangeRequestDto(
            rs.getLong("id"), rs.getLong("customer_id"), rs.getLong("applicant_id"),
            new ProfileChange(rs.getString("name"), rs.getString("business"), rs.getString("remark")),
            rs.getString("status"), nullableLong(rs, "reviewer_id"), rs.getString("review_note"),
            rs.getObject("created_at", OffsetDateTime.class));

    @Transactional
    public ChangeRequestDto submitChange(Long customerId, ProfileChange proposed) {
        CurrentUser user = require("crm:read");
        requireVisibleCustomer(customerId, user);
        if (proposed == null || proposed.remark() == null) invalid("请提交姓名、业务和备注");
        ChangeRequestDto result = jdbc.queryForObject("INSERT INTO crm_customer_change_requests " +
                "(customer_id,applicant_id,name,business,remark,base_updated_at) " +
                "SELECT id,?,?,?,?,updated_at FROM crm_customers WHERE id=? RETURNING *", CHANGE_MAPPER,
                user.id(), required(proposed.name(), 200, "客户名称"), required(proposed.business(), 64, "业务"),
                optional(proposed.remark(), 1000, ""), customerId);
        history(customerId, user.id(), "CHANGE_REQUESTED", "提交客户资料修改申请 #" + result.id(), List.of());
        return result;
    }

    public PageResult<ChangeRequestDto> changeRequests(String status, Integer page, Integer size) {
        founder("crm:read");
        PageQuery pq = PageQuery.of(page, size);
        String selected = upper(status);
        if (selected.isEmpty()) selected = "PENDING";
        if (!Set.of("PENDING","APPROVED","REJECTED").contains(selected)) invalid("审批状态非法");
        String from = " FROM crm_customer_change_requests WHERE status=?";
        Long count = jdbc.queryForObject("SELECT COUNT(*)" + from, Long.class, selected);
        return new PageResult<>(count, pq.page(), pq.size(), jdbc.query("SELECT *" + from +
                " ORDER BY id DESC LIMIT ? OFFSET ?", CHANGE_MAPPER, selected, pq.size(), pq.offset()));
    }

    @Transactional
    public ChangeRequestDto reviewChange(Long id, ChangeDecision input) {
        CurrentUser user = founder("crm:write");
        if (input == null || !Set.of("APPROVE", "REJECT").contains(upper(input.decision())))
            invalid("decision 仅支持 APPROVE 或 REJECT");
        ChangeRequestDto request = jdbc.query("SELECT * FROM crm_customer_change_requests WHERE id=? FOR UPDATE",
                CHANGE_MAPPER, id).stream().findFirst().orElseThrow(() -> new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE));
        if (!"PENDING".equals(request.status())) throw new BusinessException(ErrorCode.DATA_CONFLICT);
        boolean approve = "APPROVE".equals(upper(input.decision()));
        if (approve && jdbc.update("UPDATE crm_customers c SET name=r.name,business=r.business,remark=r.remark," +
                "updated_at=now() FROM crm_customer_change_requests r WHERE r.id=? AND c.id=r.customer_id " +
                "AND c.updated_at=r.base_updated_at", id) != 1)
            throw new BusinessException(ErrorCode.DATA_CONFLICT, "客户资料已变更，请驳回后重新申请");
        history(request.customerId(), user.id(), approve ? "CHANGE_APPROVED" : "CHANGE_REJECTED",
                "审批客户资料修改申请 #" + id, List.of());
        return jdbc.queryForObject("UPDATE crm_customer_change_requests SET status=?,reviewer_id=?," +
                "review_note=?,reviewed_at=now() WHERE id=? RETURNING *", CHANGE_MAPPER,
                approve ? "APPROVED" : "REJECTED", user.id(), optional(input.reason(), 200, ""), id);
    }

    public DuplicateCheckResult duplicateCheck(DuplicateCheckRequest request) {
        CurrentUser user = require("crm:read");
        if (request == null) invalid("查重参数不能为空");
        String name = required(request.name(), 200, "客户名称");
        List<DuplicateHitDto> hits = duplicateHits(user, name, request.phone(),
                creditCode(request.businessCreditCode()));
        return new DuplicateCheckResult(hits);
    }

    public List<OwnerOptionDto> owners(Boolean active) {
        require("crm:read");
        boolean onlyActive = active == null || active;
        return jdbc.query("SELECT u.id,u.real_name,COALESCE(d.name,'') AS department_name,u.role_code " +
                        "FROM users u LEFT JOIN departments d ON d.id=u.department_id " +
                        "WHERE TRUE" + (onlyActive ? " AND u.status='ACTIVE'" : "") +
                        " ORDER BY u.real_name,u.id",
                (rs, i) -> new OwnerOptionDto(rs.getLong("id"), rs.getString("real_name"),
                        rs.getString("department_name")), new Object[0]);
    }

    public ContactListDto contacts(Long customerId) {
        CurrentUser user = require("crm:read");
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        boolean masked = customer.sensitive() && !user.hasPermission("crm:sensitive:read");
        List<ContactDto> items = jdbc.query("SELECT id,customer_id,name,position,phone,email,note," +
                        "is_primary,status FROM crm_customer_contacts WHERE customer_id=? " +
                        "ORDER BY is_primary DESC,id",
                (rs, i) -> new ContactDto(rs.getLong("id"), rs.getLong("customer_id"), rs.getString("name"),
                        rs.getString("position"), masked ? null : rs.getString("phone"),
                        masked ? null : rs.getString("email"), rs.getString("note"),
                        rs.getBoolean("is_primary"), rs.getString("status")), customerId);
        return new ContactListDto(items);
    }

    @Transactional
    public ContactDto saveContact(Long customerId, Long contactId, ContactRequest request) {
        CurrentUser user = founder("crm:contact:write");
        requireVisibleCustomer(customerId, user);
        if (request == null) invalid("联系人资料不能为空");
        String name = required(request.name(), 64, "联系人姓名");
        String position = optional(request.position(), 64, "");
        String phone = digits(request.phone(), 64, "联系人电话");
        String email = email(request.email());
        String note = optional(request.note(), 500, "");
        String status = upper(request.status());
        if (!CONTACT_STATUSES.contains(status)) invalid("联系人状态非法");
        boolean primary = Boolean.TRUE.equals(request.isPrimary());
        if (primary && !"ACTIVE".equals(status)) invalid("主要联系人必须为有效状态");
        if (primary) jdbc.update("UPDATE crm_customer_contacts SET is_primary=false,updated_at=now() " +
                "WHERE customer_id=? AND is_primary", customerId);
        ContactDto saved;
        if (contactId == null) {
            Long id = jdbc.queryForObject("INSERT INTO crm_customer_contacts(customer_id,name,position," +
                            "phone,email,note,is_primary,status) VALUES (?,?,?,?,?,?,?,?) RETURNING id",
                    Long.class, customerId, name, position, phone, email, note, primary, status);
            saved = contactDto(customerId, id);
            history(customerId, user.id(), "CONTACT_CREATED", "新增联系人 " + name,
                    List.of(new AuditChangeDto("contact", null, name)));
        } else {
            ContactDto before = jdbc.query("SELECT id,customer_id,name,position,phone,email,note," +
                            "is_primary,status FROM crm_customer_contacts WHERE id=? AND customer_id=?",
                    contactMapper(), contactId, customerId).stream().findFirst()
                    .orElseThrow(() -> new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE));
            jdbc.update("UPDATE crm_customer_contacts SET name=?,position=?,phone=?,email=?,note=?," +
                            "is_primary=?,status=?,updated_at=now() WHERE id=? AND customer_id=?",
                    name, position, phone, email, note, primary, status, contactId, customerId);
            saved = contactDto(customerId, contactId);
            List<AuditChangeDto> changes = new ArrayList<>();
            addChange(changes, "contactName", before.name(), name);
            addChange(changes, "contactPosition", before.position(), position);
            addChange(changes, "contactPhone", maskPhone(before.phone()), maskPhone(phone));
            addChange(changes, "contactStatus", before.status(), status);
            history(customerId, user.id(), "CONTACT_UPDATED", "更新联系人 " + name, changes);
        }
        audit.success(contactId == null ? "新增客户联系人" : "编辑客户联系人", "CRM_CUSTOMER", customerId,
                AuditTrail.USER, "联系人 " + name, List.of());
        return saved;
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
            founder("crm:owner:assign");
            from = " FROM users u LEFT JOIN departments d ON d.id=u.department_id";
            where = " WHERE u.status='ACTIVE' " +
                    "AND (u.real_name ILIKE ? OR CAST(u.id AS TEXT) ILIKE ?)";
            args.add(search); args.add(search);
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
        requireAdminWeb(user);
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
        history(customerId, user.id(), "SOURCE_LINKED", type + " " + sourceId,
                List.of(new AuditChangeDto("link", null, type + " " + sourceId)));
        return requireVisibleCustomer(customerId, user);
    }

    @Transactional
    public CustomerDto assignOwner(Long customerId, AssignOwnerRequest request) {
        CurrentUser user = founder("crm:owner:assign");
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        if (request == null) invalid("负责人不能为空");
        List<Long> submitted = request.ownerIds() == null || request.ownerIds().isEmpty()
                ? (request.ownerId() == null ? List.of() : List.of(request.ownerId()))
                : request.ownerIds();
        if (submitted.isEmpty()) invalid("负责人不能为空");
        List<Long> ownerIds = validateOwners(submitted);
        String handoverNote = optional(request.handoverNote(), 200, "");
        Long ownerId = ownerIds.get(0);
        UserOrg owner = requireActiveUser(ownerId);
        jdbc.update("UPDATE crm_customers SET owner_id=?,department_id=?,team_id=?,updated_at=now() WHERE id=?",
                ownerId, owner.departmentId(), owner.teamId(), customerId);
        saveOwners(customerId, ownerIds);
        List<AuditChangeDto> changes = List.of(
                new AuditChangeDto("ownerIds", String.join(",", customer.ownerNames()),
                        ownerNames(ownerIds)),
                new AuditChangeDto("handoverNote", null, handoverNote.isEmpty() ? null : handoverNote));
        audit.success("分配客户负责人", "CRM_CUSTOMER", customerId, AuditTrail.USER,
                "负责人 " + ownerIds, changes);
        history(customerId, user.id(), "OWNER_ASSIGNED", "负责人变更：" + ownerNames(ownerIds), changes);
        return requireVisibleCustomer(customerId, user);
    }

    public PageResult<MallOrderDto> mallOrders(Long customerId, Integer page, Integer size) {
        CurrentUser user = require("crm:read");
        CustomerDto customer = requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        List<Object> args = new ArrayList<>();
        // 已确认归属的订单优先；未确认归属时按已核验的商城会员补足。
        StringBuilder condition = new StringBuilder("o.customer_id=?");
        args.add(customerId);
        String memberId = customer.linkedMallMemberId();
        if (memberId != null && !memberId.isBlank()) {
            condition.append(" OR (o.customer_id IS NULL AND o.member_id=?)");
            args.add(memberId);
        }
        String where = " WHERE (" + condition + ")";
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_orders o" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<MallOrderDto> items = jdbc.query("SELECT o.id,o.order_number,o.product_summary,o.amount_fen," +
                        "o.ordered_at,o.status,o.paid_amount_fen,o.payment_status,o.customer_id," + ORDER_DETAILS + " " +
                        "FROM crm_mall_orders o" + where +
                        " ORDER BY o.ordered_at DESC,o.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new MallOrderDto(rs.getString("order_number"), rs.getString("product_summary"),
                        rs.getLong("amount_fen"), rs.getObject("ordered_at", OffsetDateTime.class),
                        rs.getString("status"), rs.getLong("id"), customerId,
                        rs.getString("order_number"), rs.getString("product_summary"),
                        rs.getObject("ordered_at", OffsetDateTime.class),
                        nullableLong(rs, "paid_amount_fen"), rs.getString("payment_status"),
                        orderFields(rs, user.hasPermission("crm:sensitive:read"))),
                pageArgs.toArray());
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
        return jdbc.query("SELECT id,customer_id,title,total_count,used_count,service_status,version " +
                        "FROM crm_benefits WHERE customer_id=? ORDER BY id",
                benefitMapper(), customerId);
    }

    @Transactional
    public BenefitDto createBenefit(Long customerId, BenefitRequest request) {
        CurrentUser user = require("crm:benefit:write");
        requireAdminWeb(user);
        requireVisibleCustomer(customerId, user);
        if (request == null) invalid("权益资料不能为空");
        String title = required(request.title(), 200, "权益名称");
        int total = benefitTotal(request.total(), 0);
        String status = upper(request.serviceStatus());
        if (!BENEFIT_STATUSES.contains(status)) invalid("履约状态非法");
        Long id = jdbc.queryForObject("INSERT INTO crm_benefits(customer_id,title,total_count,used_count," +
                        "service_status,version) VALUES (?,?,?,0,?,0) RETURNING id",
                Long.class, customerId, title, total, status);
        audit.success("新增会员权益", "CRM_BENEFIT", id, AuditTrail.USER, "新增权益 " + title, List.of());
        history(customerId, user.id(), "BENEFIT_CREATED", "新增权益 " + title + "，共 " + total + " 次",
                List.of(new AuditChangeDto("benefit", null, title)));
        return jdbc.queryForObject("SELECT id,customer_id,title,total_count,used_count,service_status,version " +
                "FROM crm_benefits WHERE id=?", benefitMapper(), id);
    }

    @Transactional
    public BenefitDto updateBenefit(Long customerId, Long benefitId, BenefitRequest request) {
        CurrentUser user = require("crm:benefit:write");
        requireAdminWeb(user);
        requireVisibleCustomer(customerId, user);
        if (request == null || request.version() == null || request.version() < 0) invalid("权益版本不能为空");
        List<BenefitRow> rows = jdbc.query("SELECT id,customer_id,title,total_count,used_count,service_status," +
                        "version FROM crm_benefits WHERE id=? AND customer_id=? FOR UPDATE", benefitRowMapper(),
                benefitId, customerId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        BenefitRow row = rows.get(0);
        if (row.version() != request.version()) throw new BusinessException(ErrorCode.DATA_CONFLICT,
                "权益已被其他操作更新，请刷新后重试");
        String title = required(request.title(), 200, "权益名称");
        int total = benefitTotal(request.total(), row.used());
        String status = upper(request.serviceStatus());
        if (!BENEFIT_STATUSES.contains(status)) invalid("履约状态非法");
        jdbc.update("UPDATE crm_benefits SET title=?,total_count=?,service_status=?,version=version+1," +
                "updated_at=now() WHERE id=?", title, total, status, benefitId);
        List<AuditChangeDto> changes = new ArrayList<>();
        addChange(changes, "benefitTitle", row.title(), title);
        addChange(changes, "benefitTotal", String.valueOf(row.total()), String.valueOf(total));
        addChange(changes, "benefitStatus", row.status(), status);
        audit.success("调整会员权益", "CRM_BENEFIT", benefitId, AuditTrail.USER, "权益 " + title, changes);
        history(customerId, user.id(), "BENEFIT_UPDATED", "权益 " + title + " 调整为 " + total + " 次", changes);
        return jdbc.queryForObject("SELECT id,customer_id,title,total_count,used_count,service_status,version " +
                "FROM crm_benefits WHERE id=?", benefitMapper(), benefitId);
    }

    @Transactional
    public BenefitDto redeem(Long benefitId, RedeemBenefitRequest request) {
        CurrentUser user = require("crm:benefit:redeem");
        requireAdminWeb(user);
        List<BenefitRow> rows = jdbc.query(
                "SELECT id,customer_id,title,total_count,used_count,service_status,version FROM crm_benefits " +
                        "WHERE id=? FOR UPDATE", benefitRowMapper(), benefitId);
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
        jdbc.update("UPDATE crm_benefits SET used_count=?,service_status=?,version=version+1," +
                "updated_at=now() WHERE id=?", used, status, benefitId);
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
        history(row.customerId(), user.id(), "BENEFIT_REDEEMED", "权益 #" + benefitId + " 核销 #" + redemptionId,
                List.of());
        return jdbc.queryForObject("SELECT id,customer_id,title,total_count,used_count,service_status,version " +
                "FROM crm_benefits WHERE id=?", benefitMapper(), benefitId);
    }

    public List<ActivityDto> activities(Long customerId) {
        CurrentUser user = require("crm:read");
        requireVisibleCustomer(customerId, user);
        return loadActivities("a.customer_id=?", new Object[] {customerId});
    }

    @Transactional
    public ActivityDto createActivity(CreateActivityRequest request) {
        if (request == null || request.customerId() == null || request.date() == null) {
            invalid("客户和活动日期不能为空");
        }
        String kind = upper(request.kind());
        CurrentUser user = require(FOLLOW_UP.equals(kind) ? "crm:followup:write" : "crm:activity:write");
        requireVisibleCustomer(request.customerId(), user);
        String status = upper(request.status());
        if (FOLLOW_UP.equals(kind) && status.isEmpty()) status = "PLANNED";
        if (!ACTIVITY_KINDS.contains(kind) || !ACTIVITY_STATUSES.contains(status)) {
            invalid("活动类型或状态非法");
        }
        String title = required(request.title(), 200, FOLLOW_UP.equals(kind) ? "跟进事项" : "活动标题");
        String note = kindNote(kind, request.note());
        String nextPlan = optional(request.nextPlan(), 500, "");
        long revenue = request.revenueAmountFen() == null ? 0 : request.revenueAmountFen();
        if (revenue < 0) invalid("营收金额不能为负数");
        if (FOLLOW_UP.equals(kind) && revenue != 0) invalid("客户跟进不计入营收");
        LinkedHashSet<Long> participants = new LinkedHashSet<>(
                request.participantIds() == null ? List.of() : request.participantIds());
        if (participants.contains(null)) invalid("参与人员非法");
        if (!participants.isEmpty()) {
            String marks = String.join(",", Collections.nCopies(participants.size(), "?"));
            Long active = jdbc.queryForObject("SELECT COUNT(*) FROM users WHERE status='ACTIVE' AND id IN (" +
                    marks + ")", Long.class, participants.toArray());
            if (active == null || active != participants.size()) invalid("参与人员包含无效或停用账号");
        }
        Long id = jdbc.queryForObject(
                "INSERT INTO crm_activities(customer_id,kind,title,status,activity_date,owner_id,note," +
                        "revenue_amount_fen,next_plan,next_follow_up_date) " +
                        "VALUES (?,?,?,?,?,?,?,?,?,?) RETURNING id",
                Long.class, request.customerId(), kind, title, status, request.date(),
                user.id(), note, revenue, nextPlan, request.nextFollowUpDate());
        for (Long participant : participants) {
            jdbc.update("INSERT INTO crm_activity_participants(activity_id,employee_id) VALUES (?,?)", id, participant);
        }
        audit.success(FOLLOW_UP.equals(kind) ? "新增客户跟进" : "新增客户业务记录", "CRM_ACTIVITY", id,
                AuditTrail.USER, FOLLOW_UP.equals(kind) ? "创建客户跟进" : "创建业务活动", List.of());
        history(request.customerId(), user.id(), FOLLOW_UP.equals(kind) ? "FOLLOW_UP_CREATED" : "ACTIVITY_CREATED",
                (FOLLOW_UP.equals(kind) ? "跟进记录 #" : "业务记录 #") + id, List.of());
        return loadActivities("a.id=?", new Object[] {id}).get(0);
    }

    @Transactional
    public ActivityDto updateActivityProgress(Long activityId, UpdateActivityProgressRequest request) {
        CurrentUser user = requireActivityWriter(activityId);
        if (request == null || !ACTIVITY_STATUSES.contains(upper(request.status()))) invalid("业务进度非法");
        List<Long> customers = jdbc.queryForList("SELECT customer_id FROM crm_activities WHERE id=?",
                Long.class, activityId);
        if (customers.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Long customerId = customers.get(0);
        requireVisibleCustomer(customerId, user);
        jdbc.update("UPDATE crm_activities SET status=?,note=?,updated_at=now() WHERE id=?",
                upper(request.status()), noteValue(request.note()), activityId);
        history(customerId, user.id(), "ACTIVITY_PROGRESS", "业务记录 #" + activityId + " 更新为 " + upper(request.status()),
                List.of(new AuditChangeDto("status", null, upper(request.status()))));
        return loadActivities("a.id=?", new Object[]{activityId}).get(0);
    }

    @Transactional
    public ActivityDto updateActivity(Long activityId, UpdateActivityRequest request) {
        if (request == null || request.customerId() == null || request.date() == null) invalid("业务记录字段非法");
        List<ActivityRow> rows = jdbc.query("SELECT id,customer_id,kind,title,status,note,next_plan," +
                        "next_follow_up_date FROM crm_activities WHERE id=?", activityRowMapper(), activityId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        ActivityRow before = rows.get(0);
        CurrentUser user = require(FOLLOW_UP.equals(before.kind())
                ? "crm:followup:write" : "crm:activity:write");
        requireVisibleCustomer(request.customerId(), user);
        if (!request.customerId().equals(before.customerId())) invalid("业务记录归属与请求客户不一致");
        String status = upper(request.status());
        if (status.isEmpty()) status = before.status();
        if (!ACTIVITY_STATUSES.contains(status)) invalid("业务记录状态非法");
        String title = required(request.title(), 200, "活动标题");
        String note = kindNote(before.kind(), request.note());
        String nextPlan = request.nextPlan() == null ? before.nextPlan()
                : optional(request.nextPlan(), 500, "");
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
                        "next_plan=?,next_follow_up_date=?,updated_at=now() WHERE id=? AND customer_id=?",
                title, request.date(), status, note, nextPlan,
                request.nextFollowUpDate() == null && request.nextPlan() == null
                        ? before.nextFollowUpDate() : request.nextFollowUpDate(),
                activityId, request.customerId());
        if (changed != 1) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        jdbc.update("DELETE FROM crm_activity_participants WHERE activity_id=?", activityId);
        for (Long participant : participants) jdbc.update(
                "INSERT INTO crm_activity_participants(activity_id,employee_id) VALUES (?,?)",
                activityId, participant);
        history(request.customerId(), user.id(), "ACTIVITY_UPDATED", "业务记录 #" + activityId,
                List.of(new AuditChangeDto("status", before.status(), status)));
        return loadActivities("a.id=?", new Object[]{activityId}).get(0);
    }

    public PageResult<ActivityDto> followUps(Long customerId, String keyword, Integer page, Integer size) {
        CurrentUser user = require("crm:read");
        requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        StringBuilder where = new StringBuilder(" WHERE a.customer_id=? AND a.kind='" + FOLLOW_UP + "'");
        List<Object> args = new ArrayList<>();
        args.add(customerId);
        if (keyword != null && !keyword.isBlank()) {
            String pattern = "%" + keyword.trim() + "%";
            where.append(" AND (a.title ILIKE ? OR a.note ILIKE ? OR a.next_plan ILIKE ?)");
            args.add(pattern);
            args.add(pattern);
            args.add(pattern);
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_activities a" + where, Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<ActivityDto> items = jdbc.query("SELECT a.id,a.customer_id,a.kind,a.title,a.status,a.activity_date," +
                        "u.real_name AS owner_name,a.note,a.next_plan,a.next_follow_up_date " +
                        "FROM crm_activities a JOIN users u ON u.id=a.owner_id" + where +
                        " ORDER BY a.activity_date DESC,a.id DESC LIMIT ? OFFSET ?",
                activityMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public FollowUpReminderList reminders(String scope, Integer days) {
        CurrentUser user = require("crm:read");
        int window = days == null ? 3 : days;
        if (window != 3 && !FOLLOW_UP_DAYS.contains(window)) invalid("days 仅支持 3、7、30、90");
        if (scope != null && !scope.isBlank() && !"authorized".equalsIgnoreCase(scope.trim()))
            invalid("scope 仅支持 authorized");
        Scope customerScope = customerScope(user, "c");
        List<FollowUpReminderDto> items = jdbc.query("SELECT a.id,a.customer_id,c.name AS customer_name," +
                        "a.title,a.next_follow_up_date,u.real_name AS owner_name,a.next_plan,a.status " +
                        "FROM crm_activities a JOIN crm_customers c ON c.id=a.customer_id " +
                        "JOIN users u ON u.id=a.owner_id WHERE a.kind='" + FOLLOW_UP + "' " +
                        "AND a.status NOT IN ('COMPLETED','CANCELLED') " +
                        "AND a.next_follow_up_date IS NOT NULL " +
                        "AND a.next_follow_up_date <= (now() AT TIME ZONE 'Asia/Shanghai')::date + ?::int " +
                        "AND " + customerScope.sql() + " ORDER BY a.next_follow_up_date,a.id",
                (rs, i) -> new FollowUpReminderDto(rs.getLong("id"), rs.getLong("customer_id"),
                        rs.getString("customer_name"), rs.getString("title"),
                        rs.getObject("next_follow_up_date", LocalDate.class), rs.getString("next_plan"),
                        rs.getString("status"), rs.getString("owner_name")),
                appendArgs(new Object[] {window}, customerScope.args()));
        return new FollowUpReminderList(items);
    }

    public PageResult<CustomerAuditDto> customerAudit(Long customerId, String actionGroup,
            Integer page, Integer size) {
        CurrentUser user = require("crm:audit:read");
        requireVisibleCustomer(customerId, user);
        PageQuery pq = PageQuery.of(page, size);
        String group = upper(actionGroup);
        if (!group.isEmpty() && !"OWNER".equals(group)) invalid("actionGroup 仅支持 OWNER");
        StringBuilder where = new StringBuilder(" WHERE a.customer_id=?");
        List<Object> args = new ArrayList<>();
        args.add(customerId);
        if ("OWNER".equals(group)) {
            where.append(" AND (a.action ILIKE '%OWNER%' OR a.action LIKE '%负责人%')");
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM operation_audits a" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<CustomerAuditDto> items = jdbc.query(auditSelect() + where +
                        " ORDER BY a.created_at DESC,a.id DESC LIMIT ? OFFSET ?",
                auditMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public PageResult<CustomerAuditDto> customerAudits(String keyword, String operator, String source,
            String from, String to, Integer page, Integer size) {
        CurrentUser user = require("crm:audit:read");
        PageQuery pq = PageQuery.of(page, size);
        Scope scope = customerScope(user, "c");
        StringBuilder where = new StringBuilder(" WHERE a.customer_id IS NOT NULL AND ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (c.name ILIKE ? OR CAST(c.id AS TEXT)=? OR a.action ILIKE ? OR a.detail ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(keyword.trim());
            args.add(pattern);
            args.add(pattern);
        }
        if (operator != null && !operator.isBlank()) {
            where.append(" AND u.real_name=?");
            args.add(operator.trim());
        }
        if (source != null && !source.isBlank()) {
            String value = upper(source);
            if (!AUDIT_SOURCES.contains(value)) invalid("source 非法");
            where.append(" AND a.source=?");
            args.add(value);
        }
        if (from != null && !from.isBlank()) {
            where.append(" AND a.created_at>=?");
            args.add(startOfDay(from, "from"));
        }
        if (to != null && !to.isBlank()) {
            where.append(" AND a.created_at<?");
            args.add(startOfDay(to, "to").plusDays(1));
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM operation_audits a " +
                "JOIN crm_customers c ON c.id=a.customer_id LEFT JOIN users u ON u.id=a.operator_id" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<CustomerAuditDto> items = jdbc.query(auditSelect() + where +
                        " ORDER BY a.created_at DESC,a.id DESC LIMIT ? OFFSET ?",
                auditMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public RevenueSummaryDto revenue(String month) {
        Scope scope = customerScope(require("crm:revenue:read"), "c");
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
                        "FROM crm_activities a JOIN crm_customers c ON c.id=a.customer_id WHERE activity_date>=? AND activity_date<? AND status='COMPLETED' " +
                        "AND kind<>'" + FOLLOW_UP + "' AND " + scope.sql() + " GROUP BY kind ORDER BY kind",
                appendArgs(new Object[]{from, to}, scope.args()));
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
                        "u.real_name AS owner_name,a.note,a.next_plan,a.next_follow_up_date " +
                        "FROM crm_activities a " +
                        "JOIN users u ON u.id=a.owner_id WHERE " + condition +
                        " ORDER BY a.activity_date DESC,a.id DESC",
                activityMapper(), args);
        List<ActivityDto> result = new ArrayList<>();
        for (ActivityDto activity : base) {
            List<Participant> people = jdbc.query(
                    "SELECT p.employee_id,u.real_name FROM crm_activity_participants p " +
                            "JOIN users u ON u.id=p.employee_id WHERE p.activity_id=? ORDER BY p.employee_id",
                    (rs, i) -> new Participant(rs.getLong(1), rs.getString(2)), activity.id());
            result.add(new ActivityDto(activity.id(), activity.customerId(), activity.kind(), activity.title(),
                    activity.status(), activity.date(), activity.ownerName(), activity.note(),
                    people.stream().map(Participant::id).toList(),
                    people.stream().map(Participant::name).toList(),
                    activity.nextPlan(), activity.nextFollowUpDate()));
        }
        return result;
    }

    CustomerDto requireVisibleCustomer(Long id, CurrentUser user) {
        if (id == null) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Scope scope = customerScope(user, "c");
        List<Object> args = new ArrayList<>();
        args.add(id);
        args.addAll(scope.args());
        List<CustomerDto> rows = jdbc.query("SELECT " + CUSTOMER_COLUMNS + CUSTOMER_JOINS +
                " WHERE c.id=? AND " + scope.sql(), customerMapper(), args.toArray());
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return rows.get(0);
    }

    Scope customerScope(CurrentUser user, String alias) {
        if ("FOUNDER".equals(user.roleCode())) return new Scope("TRUE", List.of());
        String filter = "EXISTS (SELECT 1 FROM crm_customer_owners co WHERE co.customer_id="
                + alias + ".id AND co.employee_id=? AND co.assigned_by IS NOT NULL)";
        if (!user.hasPermission("crm:sensitive:read")) filter += " AND " + alias + ".sensitive=false";
        return new Scope(filter, List.of(user.id()));
    }

    private CurrentUser founder(String permission) {
        CurrentUser user = require(permission);
        if (!"FOUNDER".equals(user.roleCode())) throw new BusinessException(ErrorCode.FORBIDDEN);
        return user;
    }

    void requireAdminWeb(CurrentUser user) {
        if (!"ADMIN".equals(user.roleCode()) || !"WEB".equals(clientSource()))
            throw new BusinessException(ErrorCode.FORBIDDEN);
    }

    public CustomerDto customer(Long id) {
        return requireVisibleCustomer(id, require("crm:read"));
    }

    private void saveOwners(Long customerId, List<Long> ownerIds) {
        jdbc.update("DELETE FROM crm_customer_owners WHERE customer_id=?", customerId);
        int order = 0;
        for (Long owner : ownerIds) {
            jdbc.update("INSERT INTO crm_customer_owners(customer_id,employee_id,sort_order,assigned_by) VALUES (?,?,?,?)",
                    customerId, owner, order++, context.require().id());
        }
    }

    /** 整组校验负责人：去重、在职、授权范围内可分配。 */
    private List<Long> validateOwners(List<Long> submitted) {
        LinkedHashSet<Long> unique = new LinkedHashSet<>();
        for (Long id : submitted) {
            if (id == null) invalid("负责人不能为空");
            unique.add(id);
        }
        if (unique.isEmpty()) invalid("负责人不能为空");

        unique.forEach(this::requireActiveUser);
        return new ArrayList<>(unique);
    }

    private String ownerNames(List<Long> ownerIds) {
        String marks = String.join(",", Collections.nCopies(ownerIds.size(), "?"));
        Map<Long, String> names = new LinkedHashMap<>();
        jdbc.query("SELECT id,real_name FROM users WHERE id IN (" + marks + ")",
                (rs, i) -> names.put(rs.getLong(1), rs.getString(2)), ownerIds.toArray());
        return ownerIds.stream().map(id -> names.getOrDefault(id, String.valueOf(id)))
                .reduce((a, b) -> a + "、" + b).orElse("");
    }

    private void requireNoDuplicate(CurrentUser user, String name, String phone, String creditCode,
            String overrideReason) {
        // 仅电话或统一社会信用代码命中才阻止建档；同名客户允许并存，查重结果仍由查重接口返回。
        List<DuplicateHitDto> hits = duplicateHits(user, name, phone, creditCode).stream()
                .filter(hit -> hit.matchedFields().stream().anyMatch(field -> !"客户名称".equals(field)))
                .toList();
        if (hits.isEmpty()) return;
        if (blank(overrideReason) == null) {
            throw new BusinessException(ErrorCode.DATA_CONFLICT,
                    "疑似重复客户，请先查看候选并填写覆盖理由");
        }
        optional(overrideReason, 200, "");
        if (overrideReason.trim().length() < 4) invalid("覆盖查重的理由需为 4–200 字");
    }

    private List<DuplicateHitDto> duplicateHits(CurrentUser user, String name, String phone,
            String creditCode) {
        Scope scope = customerScope(user, "c");
        Map<Long, DuplicateCustomerRef> customers = new LinkedHashMap<>();
        Map<Long, LinkedHashSet<String>> fields = new LinkedHashMap<>();
        collectDuplicates("SELECT c.id,c.name FROM crm_customers c WHERE lower(btrim(c.name))=" +
                        "lower(btrim(?)) AND " + scope.sql() + " ORDER BY c.id DESC LIMIT 20",
                appendArgs(new Object[] {name}, scope.args()), customers, fields, "客户名称");
        String digits = normalizedDigits(phone);
        if (creditCode != null) {
            collectDuplicates("SELECT c.id,c.name FROM crm_customers c WHERE " +
                            "upper(btrim(c.business_credit_code))=? AND " + scope.sql() +
                            " ORDER BY c.id DESC LIMIT 20",
                    appendArgs(new Object[] {creditCode}, scope.args()), customers, fields,
                    "统一社会信用代码");
        }
        if (digits != null) {
            collectDuplicates("SELECT c.id,c.name FROM crm_customers c WHERE EXISTS(SELECT 1 FROM " +
                            "crm_customer_contacts ct WHERE ct.customer_id=c.id AND " +
                            "regexp_replace(COALESCE(ct.phone,''),'[^0-9]','','g')=?) AND " + scope.sql() +
                            " ORDER BY c.id DESC LIMIT 20",
                    appendArgs(new Object[] {digits}, scope.args()), customers, fields, "联系电话");
        }
        List<DuplicateHitDto> hits = new ArrayList<>();
        for (Map.Entry<Long, DuplicateCustomerRef> entry : customers.entrySet()) {
            hits.add(new DuplicateHitDto(entry.getValue(),
                    new ArrayList<>(fields.getOrDefault(entry.getKey(), new LinkedHashSet<>())), ""));
        }
        return hits;
    }

    private void collectDuplicates(String sql, Object[] args, Map<Long, DuplicateCustomerRef> customers,
            Map<Long, LinkedHashSet<String>> fields, String field) {
        jdbc.query(sql, (rs, i) -> {
            Long id = rs.getLong(1);
            customers.putIfAbsent(id, new DuplicateCustomerRef(id, rs.getString(2)));
            fields.computeIfAbsent(id, key -> new LinkedHashSet<>()).add(field);
            return id;
        }, args);
    }

    private ContactDto contactDto(Long customerId, Long contactId) {
        return jdbc.queryForObject("SELECT id,customer_id,name,position,phone,email,note,is_primary,status " +
                        "FROM crm_customer_contacts WHERE id=? AND customer_id=?",
                contactMapper(), contactId, customerId);
    }

    private RowMapper<ContactDto> contactMapper() {
        return (rs, i) -> new ContactDto(rs.getLong("id"), rs.getLong("customer_id"), rs.getString("name"),
                rs.getString("position"), rs.getString("phone"), rs.getString("email"),
                rs.getString("note"), rs.getBoolean("is_primary"), rs.getString("status"));
    }

    private RowMapper<CustomerDto> customerMapper() {
        return (rs, i) -> new CustomerDto(rs.getLong("id"), rs.getString("name"),
                rs.getString("category"), rs.getString("business"), rs.getString("member_tier"),
                rs.getObject("member_expires_at", LocalDate.class), rs.getString("masked_contact"),
                rs.getString("owner_name"), rs.getString("remark"),
                rs.getString("linked_mall_member_id"), rs.getString("linked_ticket_card_id"),
                rs.getLong("owner_id"), nullableLong(rs, "department_id"), nullableLong(rs, "team_id"),
                rs.getInt("annual_used"), rs.getInt("annual_total"), rs.getBoolean("sensitive"),
                ownerIds(rs), ownerNames(rs), rs.getString("business_credit_code"),
                rs.getObject("last_follow_up_at", LocalDate.class),
                rs.getObject("member_joined_at", LocalDate.class), rs.getString("member_status"), memberFields(rs));
    }

    private static List<Long> ownerIds(ResultSet rs) throws SQLException {
        String[] values = textArray(rs, "owner_ids");
        List<Long> ids = new ArrayList<>();
        for (String value : values) {
            try {
                ids.add(Long.parseLong(value));
            } catch (NumberFormatException ignored) {
                // 历史异常数据不影响列表展示。
            }
        }
        if (ids.isEmpty()) {
            Long primary = nullableLong(rs, "owner_id");
            if (primary != null) ids.add(primary);
        }
        return ids;
    }

    private static List<String> ownerNames(ResultSet rs) throws SQLException {
        List<String> names = new ArrayList<>(List.of(textArray(rs, "owner_names")));
        if (names.isEmpty()) names.add(rs.getString("owner_name"));
        return names;
    }

    private static String[] textArray(ResultSet rs, String column) throws SQLException {
        java.sql.Array array = rs.getArray(column);
        if (array == null) return new String[0];
        Object value = array.getArray();
        if (value instanceof String[] strings) return strings;
        if (value instanceof Object[] objects) {
            String[] result = new String[objects.length];
            for (int i = 0; i < objects.length; i++) {
                result[i] = objects[i] == null ? "" : String.valueOf(objects[i]);
            }
            return result;
        }
        return new String[0];
    }

    private RowMapper<BenefitDto> benefitMapper() {
        return (rs, i) -> new BenefitDto(rs.getLong("id"), rs.getLong("customer_id"),
                rs.getString("title"), rs.getInt("total_count"), rs.getInt("used_count"),
                rs.getString("service_status"), rs.getLong("version"));
    }

    private RowMapper<BenefitRow> benefitRowMapper() {
        return (rs, i) -> new BenefitRow(rs.getLong("id"), rs.getLong("customer_id"),
                rs.getString("title"), rs.getInt("total_count"), rs.getInt("used_count"),
                rs.getString("service_status"), rs.getLong("version"));
    }

    private RowMapper<ActivityDto> activityMapper() {
        return (rs, i) -> new ActivityDto(rs.getLong("id"), rs.getLong("customer_id"),
                rs.getString("kind"), rs.getString("title"), rs.getString("status"),
                rs.getObject("activity_date", LocalDate.class), rs.getString("owner_name"),
                rs.getString("note"), List.of(), List.of(), rs.getString("next_plan"),
                rs.getObject("next_follow_up_date", LocalDate.class));
    }

    private RowMapper<ActivityRow> activityRowMapper() {
        return (rs, i) -> new ActivityRow(rs.getLong("id"), rs.getLong("customer_id"),
                rs.getString("kind"), rs.getString("title"), rs.getString("status"),
                rs.getString("note"), rs.getString("next_plan"),
                rs.getObject("next_follow_up_date", LocalDate.class));
    }

    private String auditSelect() {
        return "SELECT a.id,a.customer_id,c.name AS customer_name,a.action,u.real_name AS real_name," +
                "a.created_at,a.detail,a.source FROM operation_audits a " +
                "LEFT JOIN crm_customers c ON c.id=a.customer_id " +
                "LEFT JOIN users u ON u.id=a.operator_id ";
    }

    private RowMapper<CustomerAuditDto> auditMapper() {
        return (rs, i) -> {
            Detail detail = parseDetail(rs.getString("detail"));
            return new CustomerAuditDto(rs.getLong("id"), nullableLong(rs, "customer_id"),
                    rs.getString("customer_name"), rs.getString("action"), rs.getString("real_name"),
                    rs.getObject("created_at", OffsetDateTime.class), detail.summary(),
                    rs.getString("source"), detail.changes());
        };
    }

    private Detail parseDetail(String raw) {
        if (raw == null || raw.isBlank()) return new Detail("", List.of());
        String trimmed = raw.trim();
        if (!trimmed.startsWith("{")) return new Detail(trimmed, List.of());
        try {
            JsonNode root = json.readTree(trimmed);
            if (root == null || !root.isObject()) return new Detail(trimmed, List.of());
            List<AuditChangeDto> changes = new ArrayList<>();
            JsonNode nodes = root.get("changes");
            if (nodes != null && nodes.isArray()) {
                for (JsonNode node : nodes) {
                    changes.add(new AuditChangeDto(text(node, "field"), text(node, "before"),
                            text(node, "after")));
                }
            }
            String summary = text(root, "summary");
            return new Detail(summary == null ? "" : summary, changes);
        } catch (JsonProcessingException exception) {
            return new Detail(trimmed, List.of());
        }
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.get(field);
        return value == null || value.isNull() ? null : value.asText();
    }

    private CurrentUser require(String permission) {
        CurrentUser user = context.require();
        if (!user.hasPermission(permission)) throw new BusinessException(ErrorCode.FORBIDDEN);
        return user;
    }

    private CurrentUser requireActivityWriter(Long activityId) {
        List<String> kinds = jdbc.queryForList("SELECT kind FROM crm_activities WHERE id=?",
                String.class, activityId);
        if (kinds.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return require(FOLLOW_UP.equals(kinds.get(0)) ? "crm:followup:write" : "crm:activity:write");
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

    void history(Long customerId, Long actorId, String action, String summary,
            List<AuditChangeDto> changes) {
        Map<String, Object> detail = new LinkedHashMap<>();
        detail.put("source", clientSource());
        detail.put("summary", summary);
        if (changes != null && !changes.isEmpty()) detail.put("changes", changes);
        String payload;
        try {
            payload = json.writeValueAsString(detail);
        } catch (JsonProcessingException exception) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        }
        jdbc.update("INSERT INTO operation_audits(operator_id,action,object_type,object_id,detail,result," +
                        "customer_id,source) VALUES (?,?,'CRM_CUSTOMER',?,?,'SUCCESS',?,?)",
                actorId, action, String.valueOf(customerId), payload, customerId, clientSource());
    }

    /** 可信调用端标识由客户端请求头声明，缺省按移动端兼容处理。 */
    private String clientSource() {
        ServletRequestAttributes attributes =
                (ServletRequestAttributes) RequestContextHolder.getRequestAttributes();
        if (attributes == null) return "SYSTEM";
        String value = attributes.getRequest().getHeader(CLIENT_SOURCE_HEADER);
        if (value == null) return "MOBILE";
        String source = value.trim().toUpperCase();
        return AUDIT_SOURCES.contains(source) ? source : "MOBILE";
    }

    private static Object[] appendArgs(Object[] head, List<Object> tail) {
        Object[] result = new Object[head.length + tail.size()];
        System.arraycopy(head, 0, result, 0, head.length);
        for (int i = 0; i < tail.size(); i++) result[head.length + i] = tail.get(i);
        return result;
    }

    private static void addChange(List<AuditChangeDto> changes, String field, String before, String after) {
        if (java.util.Objects.equals(before, after)) return;
        changes.add(new AuditChangeDto(field, before, after));
    }

    private static int benefitTotal(Integer total, int used) {
        if (total == null || total < 1) invalid("权益次数需为 1–2147483647 的整数");
        if (total < used) throw new BusinessException(ErrorCode.DATA_CONFLICT, "权益次数不能小于已用次数");
        return total;
    }

    private static Long parseId(String value, String label) {
        try {
            return Long.parseLong(value.trim());
        } catch (NumberFormatException exception) {
            invalid(label + " 非法");
            return null;
        }
    }

    private static String creditCode(String value) {
        String clean = blank(value);
        if (clean == null) return null;
        String upperValue = clean.toUpperCase(java.util.Locale.ROOT);
        if (upperValue.length() > 64) invalid("统一社会信用代码最多 64 字");
        return upperValue;
    }

    private static String normalizedDigits(String value) {
        String clean = blank(value);
        if (clean == null) return null;
        String digits = clean.replaceAll("[^0-9]", "");
        return digits.isEmpty() ? null : digits;
    }

    private static String digits(String value, int max, String label) {
        String clean = blank(value);
        if (clean == null) return null;
        String digits = clean.replaceAll("[^0-9]", "");
        if (!digits.equals(clean) || digits.length() < 6 || digits.length() > 20 || clean.length() > max)
            invalid(label + "格式不正确");
        return digits;
    }

    private static String email(String value) {
        String clean = blank(value);
        if (clean == null) return null;
        if (clean.length() > 200 || !clean.matches("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")) invalid("联系人邮箱格式不正确");
        return clean;
    }

    private static String maskPhone(String phone) {
        String clean = blank(phone);
        if (clean == null) return null;
        return clean.length() <= 4 ? "****" : "****" + clean.substring(clean.length() - 4);
    }

    private static OffsetDateTime startOfDay(String value, String label) {
        try {
            return LocalDate.parse(value.trim()).atStartOfDay().atOffset(ZoneOffset.ofHours(8));
        } catch (DateTimeParseException exception) {
            invalid(label + " 必须为 YYYY-MM-DD");
            return null;
        }
    }

    private static String noteValue(String note) {
        return optional(note, 2000, "");
    }

    private static String kindNote(String kind, String note) {
        return optional(note, FOLLOW_UP.equals(kind) ? 2000 : 1000, "");
    }

    private static Long nullableLong(ResultSet rs, String column) throws SQLException {
        return rs.getObject(column) == null ? null : rs.getLong(column);
    }

    private static String required(String value, int max, String label) {
        String clean = value == null ? "" : value.trim();
        if (clean.isEmpty() || clean.length() > max) invalid(label + "不能为空且长度不能超过 " + max);
        return clean;
    }

    private static String optional(String value, int max, String fallback) {
        String clean = value == null ? fallback : value.trim();
        if (clean != null && clean.length() > max) invalid("字段长度不能超过 " + max);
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
    private record BenefitRow(Long id, Long customerId, String title, int total, int used,
            String status, long version) {
    }
    private record ActivityRow(Long id, Long customerId, String kind, String title, String status,
            String note, String nextPlan, LocalDate nextFollowUpDate) {
    }
    private record Participant(Long id, String name) {
    }
    private record Detail(String summary, List<AuditChangeDto> changes) {
    }
}
