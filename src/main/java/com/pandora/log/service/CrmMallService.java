package com.pandora.log.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeFormatterBuilder;
import java.time.format.DateTimeParseException;
import java.time.temporal.TemporalAccessor;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.common.PageQuery;
import com.pandora.log.common.PageResult;
import com.pandora.log.common.XlsxReader;
import com.pandora.log.dto.AdminDtos.AuditChangeDto;
import com.pandora.log.dto.CrmDtos.CandidateDto;
import com.pandora.log.dto.CrmDtos.CustomerDto;
import com.pandora.log.dto.CrmDtos.ImportBatchDto;
import com.pandora.log.dto.CrmDtos.ImportCommitRequest;
import com.pandora.log.dto.CrmDtos.ImportLinkedRowDto;
import com.pandora.log.dto.CrmDtos.ImportRowCandidateDto;
import com.pandora.log.dto.CrmDtos.ImportRowDto;
import com.pandora.log.dto.CrmDtos.ImportRowLinkRequest;
import com.pandora.log.dto.CrmDtos.MallMemberDto;
import com.pandora.log.dto.CrmDtos.MallOrderLinkRequest;
import com.pandora.log.dto.CrmDtos.MallOrderRowDto;
import com.pandora.log.security.CurrentUserContext;

/**
 * 商城会员、订单与管理端 Excel 导入。导入预览不写正式订单，提交阶段才落库。
 */
@Service
public class CrmMallService {
    private static final String MALL_READ = "crm:mall:read";
    private static final String IMPORT_WRITE = "crm:mall-import:write";
    private static final String LINK_WRITE = "crm:link:write";
    private static final Set<String> ROW_STATUSES =
            Set.of("READY", "DUPLICATE", "INVALID", "UNMATCHED", "IMPORTED");
    private static final long FILE_LIMIT = 15L * 1024 * 1024;
    private static final ZoneOffset BEIJING = ZoneOffset.ofHours(8);
    private static final DateTimeFormatter FLEXIBLE_TIME = new DateTimeFormatterBuilder()
            .appendPattern("yyyy-M-d")
            .optionalStart().appendLiteral(' ').appendPattern("H:m")
            .optionalStart().appendLiteral(':').appendPattern("s").optionalEnd()
            .optionalEnd()
            .toFormatter(Locale.ROOT);

    private final JdbcTemplate jdbc;
    private final CurrentUserContext context;
    private final CrmService crm;
    private final AuditTrail audit;
    private final ObjectMapper json;

    public CrmMallService(JdbcTemplate jdbc, CurrentUserContext context, CrmService crm,
            AuditTrail audit, ObjectMapper json) {
        this.jdbc = jdbc;
        this.context = context;
        this.crm = crm;
        this.audit = audit;
        this.json = json;
    }

    // =====================================================
    // 商城会员与订单
    // =====================================================

    public PageResult<MallMemberDto> members(String keyword, String linked, Integer page, Integer size) {
        CrmService.Scope scope = crm.customerScope(require(MALL_READ), "c");
        PageQuery pq = PageQuery.of(page, size);
        String from = " FROM crm_mall_members m LEFT JOIN crm_customers c ON c.id=m.verified_customer_id";
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (m.member_id ILIKE ? OR m.user_name ILIKE ? OR c.name ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(pattern);
            args.add(pattern);
        }
        Boolean linkedOnly = parseLinked(linked);
        if (linkedOnly != null) {
            where.append(linkedOnly ? " AND m.verified_customer_id IS NOT NULL"
                    : " AND m.verified_customer_id IS NULL");
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*)" + from + where, Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<MallMemberDto> items = jdbc.query("SELECT m.member_id," +
                        "m.user_name AS member_name,m.user_name,m.member_note,m.member_expires_on,m.saved_amount_fen,m.activity_count,m.non_winning_count," +
                        "'' AS member_tier,'' AS masked_contact,m.created_at," +
                        "c.id AS customer_id,c.name AS customer_name" + from + where +
                        " ORDER BY m.created_at DESC,m.member_id LIMIT ? OFFSET ?",
                (rs, i) -> new MallMemberDto(rs.getString("member_id"), rs.getString("member_name"),
                        rs.getString("member_tier"), rs.getString("masked_contact"),
                        rs.getObject("created_at", OffsetDateTime.class),
                        nullableLong(rs, "customer_id"), rs.getString("customer_name"),
                        rs.getObject("member_expires_on", LocalDate.class), CrmService.memberFields(rs)),
                pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public PageResult<MallOrderRowDto> orders(String keyword, String linked, Integer page, Integer size) {
        CurrentUser user = require(MALL_READ);
        CrmService.Scope scope = crm.customerScope(user, "oc");
        PageQuery pq = PageQuery.of(page, size);
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if ("ADMIN".equals(user.roleCode())) where = new StringBuilder(" WHERE (oc.id IS NULL OR (" + scope.sql() + "))");
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (o.order_number ILIKE ? OR o.product_summary ILIKE ? " +
                    "OR o.user_name ILIKE ? OR o.member_id ILIKE ? OR oc.name ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            for (int i = 0; i < 5; i++) args.add(pattern);
        }
        Boolean linkedOnly = parseLinked(linked);
        if (linkedOnly != null) where.append(linkedOnly ? " AND oc.id IS NOT NULL" : " AND oc.id IS NULL");
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM (SELECT o.id " + orderFrom() + where +
                ") t", Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<MallOrderRowDto> items = jdbc.query(orderSelect() + where +
                " ORDER BY o.ordered_at DESC,o.id DESC LIMIT ? OFFSET ?", orderMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public PageResult<CandidateDto> orderCandidates(Long orderId, String keyword, Integer page,
            Integer size) {
        CurrentUser user = require(MALL_READ);
        requireOrderAccess(orderId, user);
        PageQuery pq = PageQuery.of(page, size);
        CrmService.Scope scope = crm.customerScope(user, "c");
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        where.append(" AND (c.name ILIKE ? OR CAST(c.id AS TEXT) ILIKE ?)");
        String pattern = "%" + (keyword == null ? "" : keyword.trim()) + "%";
        args.add(pattern);
        args.add(pattern);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_customers c" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<CandidateDto> items = jdbc.query("SELECT CAST(c.id AS TEXT) AS id,c.name AS label," +
                        "COALESCE(c.masked_contact,'') AS detail FROM crm_customers c" + where +
                        " ORDER BY c.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new CandidateDto(rs.getString("id"), rs.getString("label"),
                        rs.getString("detail")), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    @Transactional
    public MallOrderRowDto linkOrder(Long orderId, MallOrderLinkRequest request) {
        CurrentUser user = require(LINK_WRITE);
        if (request == null || request.customerId() == null) invalid("请选择要关联的客户");
        CustomerDto customer = crm.requireVisibleCustomer(request.customerId(), user);
        OrderLinkRow order = jdbc.query("SELECT id,customer_id,order_number FROM crm_mall_orders " +
                        "WHERE id=? FOR UPDATE", (rs, i) -> new OrderLinkRow(rs.getLong("id"),
                        nullableLong(rs, "customer_id"), rs.getString("order_number")), orderId)
                .stream().findFirst().orElseThrow(() -> new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE));
        requireOrderAccess(orderId, user);
        if (order.customerId() != null) {
            if (order.customerId().equals(request.customerId())) return orderRow(orderId);
            throw new BusinessException(ErrorCode.DATA_CONFLICT, "订单已关联其他客户，不能自动改绑");
        }
        jdbc.update("UPDATE crm_mall_orders SET customer_id=?,updated_at=now() WHERE id=? AND customer_id IS NULL",
                request.customerId(), orderId);
        audit.success("关联商城订单", "CRM_CUSTOMER", customer.id(), AuditTrail.USER,
                "订单 " + order.orderNumber(), List.of());
        crm.history(customer.id(), user.id(), "ORDER_LINKED", "关联商城订单 " + order.orderNumber(),
                List.of(new AuditChangeDto("order", null, order.orderNumber())));
        return orderRow(orderId);
    }

    // =====================================================
    // 导入批次
    // =====================================================

    public PageResult<ImportBatchDto> batches(String keyword, Integer page, Integer size) {
        CurrentUser user = require(IMPORT_WRITE);
        PageQuery pq = PageQuery.of(page, size);
        StringBuilder where = new StringBuilder(" WHERE b.operator_id=?");
        List<Object> args = new ArrayList<>(List.of(user.id()));
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (b.file_name ILIKE ? OR b.batch_no ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(pattern);
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_import_batches b" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<ImportBatchDto> items = jdbc.query("SELECT b.* FROM crm_mall_import_batches b" + where +
                " ORDER BY b.created_at DESC,b.id DESC LIMIT ? OFFSET ?", batchMapper(), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public ImportBatchDto batch(Long batchId) {
        require(IMPORT_WRITE);
        return loadBatch(batchId);
    }

    public PageResult<ImportRowDto> rows(Long batchId, String status, Integer page, Integer size) {
        require(IMPORT_WRITE);
        loadBatch(batchId);
        PageQuery pq = PageQuery.of(page, size);
        StringBuilder where = new StringBuilder(" WHERE r.batch_id=?");
        List<Object> args = new ArrayList<>();
        args.add(batchId);
        if (status != null && !status.isBlank()) {
            String value = status.trim().toUpperCase(Locale.ROOT);
            if (!ROW_STATUSES.contains(value)) invalid("status 非法");
            where.append(" AND r.status=?");
            args.add(value);
        }
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_mall_import_rows r" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<ImportRowDto> items = jdbc.query("SELECT r.id,r.source_row_number,r.order_number,r.status," +
                        "r.customer_id,c.name AS customer_name,r.raw_data->>'会员备注' AS member_note,r.parsed_data,r.validation_errors," +
                        "r.match_type,r.match_reasons FROM crm_mall_import_rows r " +
                        "LEFT JOIN crm_customers c ON c.id=r.customer_id" + where +
                        " ORDER BY r.source_row_number LIMIT ? OFFSET ?",
                (rs, i) -> rowDto(rs), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    public PageResult<ImportRowCandidateDto> rowCandidates(Long batchId, Long rowId, String keyword,
            Integer page, Integer size) {
        CurrentUser user = require(IMPORT_WRITE);
        loadBatch(batchId);
        requireRow(batchId, rowId);
        PageQuery pq = PageQuery.of(page, size);
        CrmService.Scope scope = crm.customerScope(user, "c");
        StringBuilder where = new StringBuilder(" WHERE ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        where.append(" AND (c.name ILIKE ? OR CAST(c.id AS TEXT) ILIKE ?)");
        String pattern = "%" + (keyword == null ? "" : keyword.trim()) + "%";
        args.add(pattern);
        args.add(pattern);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM crm_customers c" + where,
                Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<ImportRowCandidateDto> items = jdbc.query("SELECT c.id,c.name," +
                        "COALESCE(c.masked_contact,'') AS masked_contact,c.category " +
                        "FROM crm_customers c" + where + " ORDER BY c.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> new ImportRowCandidateDto(rs.getLong("id"), rs.getString("name"),
                        rs.getString("masked_contact"), rs.getString("category")), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    @Transactional
    public ImportBatchDto linkRow(Long batchId, Long rowId, ImportRowLinkRequest request) {
        CurrentUser user = require(IMPORT_WRITE);
        throw new BusinessException(ErrorCode.VALIDATION_FAILED, "请修正会员备注并重新上传");
    }

    @Transactional
    public ImportBatchDto commit(Long batchId, ImportCommitRequest request) {
        CurrentUser user = require(IMPORT_WRITE);
        if (request == null || request.version() == null || request.version() < 0) invalid("批次版本不能为空");
        BatchState batch = lockBatch(batchId);
        if (!"PREVIEW".equals(batch.status()))
            throw new BusinessException(ErrorCode.DATA_CONFLICT, "批次已提交，不能重复导入");
        if (batch.version() != request.version())
            throw new BusinessException(ErrorCode.DATA_CONFLICT, "批次已被其他操作更新，请刷新后重试");
        List<ImportRowState> ready = jdbc.query("SELECT id,source_row_number,order_number,customer_id," +
                        "parsed_data FROM crm_mall_import_rows WHERE batch_id=? AND status='READY' " +
                        "ORDER BY source_row_number", (rs, i) -> new ImportRowState(rs.getLong("id"),
                        rs.getInt("source_row_number"), rs.getString("order_number"),
                        nullableLong(rs, "customer_id"), rs.getString("parsed_data"), "READY"),
                batchId);
        if (ready.isEmpty()) throw new BusinessException(ErrorCode.DATA_CONFLICT, "没有可导入的订单");
        // Keep name uniqueness and assignments stable between final validation and insertion.
        jdbc.execute("LOCK TABLE crm_customers, crm_customer_owners IN SHARE MODE");
        int imported = 0;
        for (ImportRowState row : ready) {
            if (row.customerId() == null || row.orderNumber() == null || row.orderNumber().isBlank())
                throw new BusinessException(ErrorCode.DATA_CONFLICT,
                        "第 " + row.sourceRowNumber() + " 行缺少客户归属或订单号");
            if (Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM crm_mall_orders " +
                    "WHERE order_number=?)", Boolean.class, row.orderNumber())))
                throw new BusinessException(ErrorCode.DATA_CONFLICT,
                        "第 " + row.sourceRowNumber() + " 行订单号已存在，请重新预览");
            crm.requireVisibleCustomer(row.customerId(), user);
            JsonNode parsed = parseObject(row.parsedData());
            if (!row.customerId().equals(matchMemberNote(text(parsed, "memberNote"), user)))
                throw new BusinessException(ErrorCode.DATA_CONFLICT, "会员备注匹配已变化，请重新上传预览");
            Long amountFen = nullableLongValue(parsed, "amountFen");
            OffsetDateTime orderedAt = offset(parsed, "orderedAt");
            if (amountFen == null || orderedAt == null)
                throw new BusinessException(ErrorCode.DATA_CONFLICT,
                        "第 " + row.sourceRowNumber() + " 行金额或下单时间无效，请重新预览");
            Long orderId = jdbc.queryForObject("INSERT INTO crm_mall_orders(member_id,order_number," +
                            "product_summary,amount_fen,ordered_at,status,customer_id,paid_amount_fen," +
                            "payment_status,transaction_number,recipient_name,recipient_phone," +
                            "recipient_address,courier_company,tracking_number,import_batch_id,user_name,member_note,member_expires_on," +
                            "saved_amount_fen,activity_count,non_winning_count) " +
                            "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?::date,?,?,?) RETURNING id",
                    Long.class,
                    text(parsed, "memberId"),
                    row.orderNumber(),
                    defaultText(text(parsed, "productSummary"), "商城订单"),
                    amountFen,
                    orderedAt,
                    defaultText(text(parsed, "orderStatus"), "UNKNOWN"),
                    row.customerId(),
                    nullableLongValue(parsed, "paidAmountFen"),
                    text(parsed, "paymentStatus"),
                    text(parsed, "transactionNumber"),
                    text(parsed, "recipientName"),
                    text(parsed, "recipientPhone"),
                    text(parsed, "recipientAddress"),
                    text(parsed, "courierCompany"),
                    text(parsed, "trackingNumber"), batchId, text(parsed,"memberName"), text(parsed,"memberNote"),
                    text(parsed,"memberExpiresOn"), nullableLongValue(parsed,"savedAmountFen"),
                    nullableLongValue(parsed,"activityCount"), nullableLongValue(parsed,"nonWinningCount"));
            jdbc.update("UPDATE crm_mall_import_rows SET status='IMPORTED',imported_order_id=?," +
                    "version=version+1,updated_at=now() WHERE id=?", orderId, row.id());
            imported++;
        }
        jdbc.update("UPDATE crm_mall_import_batches SET status='COMMITTED',version=version+1," +
                        "committed_by=?,committed_at=now(),ready_count=?,imported_count=?,updated_at=now() " +
                        "WHERE id=?", user.id(), imported, imported, batchId);
        audit.success("提交商城订单导入", "CRM_MALL_IMPORT", batchId, AuditTrail.USER,
                "导入 " + imported + " 条订单", List.of());
        return loadBatch(batchId);
    }

    @Transactional
    public ImportBatchDto upload(MultipartFile file) {
        CurrentUser user = require(IMPORT_WRITE);
        if (file == null || file.isEmpty()) invalid("请选择要导入的 .xlsx 文件");
        String fileName = safeFileName(file.getOriginalFilename());
        if (!fileName.toLowerCase(Locale.ROOT).endsWith(".xlsx")) invalid("仅支持 .xlsx 文件");
        if (file.getSize() > FILE_LIMIT) invalid("文件不能超过 15 MB");
        byte[] bytes;
        try {
            bytes = file.getBytes();
        } catch (java.io.IOException exception) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "文件读取失败");
        }
        if (bytes.length == 0 || bytes.length > FILE_LIMIT) invalid("文件不能为空且不能超过 15 MB");
        if (bytes.length < 4 || bytes[0] != 'P' || bytes[1] != 'K') invalid("文件内容不是有效的 .xlsx");
        List<XlsxReader.Row> sheet = XlsxReader.readFirstSheet(bytes);
        if (sheet.isEmpty()) invalid("Excel 没有可导入的数据");
        Map<String, Integer> header = headerIndex(sheet.get(0));
        if (!header.containsKey("会员备注")) invalid("模板缺少会员备注列");
        Integer orderColumn = header.get("订单编号");
        if (orderColumn == null) invalid("模板缺少订单编号列，请使用商城订单模板");
        Long batchId = jdbc.queryForObject("INSERT INTO crm_mall_import_batches(batch_no,file_name," +
                        "file_sha256,status,version,operator_id) VALUES (?,?,?,'PREVIEW',0,?) RETURNING id",
                Long.class, batchNo(), fileName, sha256(bytes), user.id());
        ParsedFile parsed = parse(sheet, header);
        storeRows(batchId, parsed, user);
        refreshCounts(batchId);
        audit.success("上传商城订单预览", "CRM_MALL_IMPORT", batchId, AuditTrail.USER,
                "文件 " + fileName, List.of());
        return loadBatch(batchId);
    }

    // =====================================================
    // 解析
    // =====================================================

    private ParsedFile parse(List<XlsxReader.Row> sheet, Map<String, Integer> header) {
        List<ParsedRow> rows = new ArrayList<>();
        List<String> orderNumbers = new ArrayList<>();
        for (XlsxReader.Row row : sheet) {
            if (row.number() <= 1) continue;
            String orderNumber = value(row, header, "订单编号");
            boolean blankRow = row.cells().stream().allMatch(cell -> cell == null || cell.isBlank());
            if (blankRow) continue;
            List<String> errors = new ArrayList<>();
            String amountRaw = value(row, header, "订单金额");
            Long amountFen = parseMoneyFen(amountRaw);
            if (blankText(amountRaw)) {
                errors.add("缺少订单金额");
            } else if (amountFen == null) {
                errors.add("订单金额无法识别");
            }
            String paidRaw = value(row, header, "实付金额");
            Long paidAmountFen = parseMoneyFen(paidRaw);
            if (!blankText(paidRaw) && paidAmountFen == null) errors.add("实付金额无法识别");
            String orderedRaw = value(row, header, "下单时间");
            OffsetDateTime orderedAt = parseOrderedAt(orderedRaw);
            if (orderedAt == null) errors.add("下单时间无法识别");
            if (blankText(orderNumber)) errors.add("缺少订单编号");
            Map<String, String> raw = new LinkedHashMap<>();
            for (Map.Entry<String, Integer> entry : header.entrySet()) {
                String cell = row.cell(entry.getValue());
                raw.put(entry.getKey(), cell);
            }
            Map<String, Object> parsedData = new LinkedHashMap<>();
            parsedData.put("orderNumber", orderNumber);
            parsedData.put("productSummary", value(row, header, "商品信息"));
            parsedData.put("amountFen", amountFen);
            parsedData.put("paidAmountFen", paidAmountFen);
            parsedData.put("orderStatus", value(row, header, "订单状态"));
            parsedData.put("orderedAt", orderedAt == null ? null : orderedAt.toString());
            parsedData.put("paymentStatus", value(row, header, "支付状态"));
            parsedData.put("transactionNumber", value(row, header, "交易单号"));
            parsedData.put("memberName", value(row, header, "用户名称"));
            parsedData.put("memberId", null);
            parsedData.put("memberNote", value(row, header, "会员备注"));
            String expires = value(row, header, "会员到期日");
            OffsetDateTime expiry = parseOrderedAt(expires);
            if (!blankText(expires) && expiry == null) errors.add("会员到期日无法识别");
            parsedData.put("memberExpiresOn", expiry == null ? null : expiry.toLocalDate().toString());
            String saved = value(row, header, "会员权益已省金额");
            Long savedFen = parseMoneyFen(saved);
            if (!blankText(saved) && savedFen == null) errors.add("会员权益已省金额无法识别");
            parsedData.put("savedAmountFen", savedFen);
            parsedData.put("activityCount", countCell(value(row, header, "活动参与次数"), errors, "活动参与次数"));
            parsedData.put("nonWinningCount", countCell(value(row, header, "未中奖次数"), errors, "未中奖次数"));
            parsedData.put("recipientName", value(row, header, "收货人"));
            parsedData.put("recipientPhone", value(row, header, "手机号"));
            parsedData.put("recipientAddress", value(row, header, "收货地址"));
            parsedData.put("courierCompany", value(row, header, "快递公司"));
            parsedData.put("trackingNumber", value(row, header, "快递单号"));
            String status = !errors.isEmpty() ? "INVALID" : "UNMATCHED";
            rows.add(new ParsedRow(row.number(), orderNumber, errors, raw, parsedData, status));
            if (errors.isEmpty() && !blankText(orderNumber)) orderNumbers.add(orderNumber.trim());
        }
        Set<String> existing = new LinkedHashSet<>();
        if (!orderNumbers.isEmpty()) {
            String marks = String.join(",", java.util.Collections.nCopies(orderNumbers.size(), "?"));
            existing.addAll(jdbc.queryForList("SELECT order_number FROM crm_mall_orders WHERE order_number IN (" +
                    marks + ")", String.class, orderNumbers.toArray()));
        }
        Set<String> seen = new LinkedHashSet<>();
        List<ParsedRow> resolved = new ArrayList<>();
        for (ParsedRow row : rows) {
            if (!"UNMATCHED".equals(row.status())) {
                resolved.add(row);
                continue;
            }
            String normalized = row.orderNumber().trim();
            boolean duplicate = existing.contains(normalized) || !seen.add(normalized);
            resolved.add(new ParsedRow(row.rowNumber(), row.orderNumber(), row.errors(), row.raw(),
                    row.parsed(), duplicate ? "DUPLICATE" : "UNMATCHED"));
        }
        return new ParsedFile(resolved);
    }

    private static Integer countCell(String raw, List<String> errors, String field) {
        if (blankText(raw)) return null;
        try {
            int count = new BigDecimal(raw.trim()).intValueExact();
            if (count >= 0) return count;
        } catch (ArithmeticException | NumberFormatException ignored) {
            // Return a row-level validation error alongside any other invalid cells.
        }
        errors.add(field + "必须为非负整数");
        return null;
    }

    private Long matchMemberNote(String note, CurrentUser user) {
        if (blankText(note)) return null;
        CrmService.Scope scope = crm.customerScope(user, "c");
        List<Object> args = new ArrayList<>();
        args.add(note.strip());
        args.addAll(scope.args());
        List<Long> matches = jdbc.queryForList("SELECT c.id FROM crm_customers c WHERE btrim(c.name)=? AND "
                + scope.sql() + " LIMIT 2", Long.class, args.toArray());
        return matches.size() == 1 ? matches.get(0) : null;
    }

    private void storeRows(Long batchId, ParsedFile parsed, CurrentUser user) {
        for (ParsedRow row : parsed.rows()) {
            boolean eligible = "UNMATCHED".equals(row.status());
            Long customer = eligible ? matchMemberNote(textValue(row.raw(), "会员备注"), user) : null;
            List<String> reasons = !eligible ? List.of() : List.of(customer == null
                    ? "请核对会员备注与已分配客户姓名，确保唯一匹配" : "会员备注匹配");
            jdbc.update("INSERT INTO crm_mall_import_rows(batch_id,source_row_number,raw_data,parsed_data," +
                            "order_number,transaction_number,customer_id,status,validation_errors," +
                            "match_type,match_reasons) VALUES (?,?,?::jsonb,?::jsonb,?,?,?,?,?::jsonb,?,?::jsonb)",
                    batchId, row.rowNumber(), writeJson(row.raw()), writeJson(row.parsed()),
                    blankText(row.orderNumber()) ? null : row.orderNumber().trim(),
                    textValue(row.raw(), "交易单号"), customer, customer == null ? row.status() : "READY",
                    writeJson(row.errors()), customer == null ? "NONE" : "MEMBER_NOTE", writeJson(reasons));
        }
        int total = parsed.rows().size();
        if (total == 0) invalid("Excel 没有可导入的订单行");
    }

    private void refreshCounts(Long batchId) {
        jdbc.update("UPDATE crm_mall_import_batches b SET " +
                        "total_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id)," +
                        "ready_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id AND r.status='READY')," +
                        "duplicate_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id AND r.status='DUPLICATE')," +
                        "invalid_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id AND r.status='INVALID')," +
                        "unmatched_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id AND r.status='UNMATCHED')," +
                        "imported_count=(SELECT COUNT(*) FROM crm_mall_import_rows r WHERE r.batch_id=b.id AND r.status='IMPORTED')," +
                        "updated_at=now() WHERE b.id=?", batchId);
    }

    // =====================================================
    // 查询辅助
    // =====================================================

    private String orderFrom() {
        return " FROM crm_mall_orders o " +
                "LEFT JOIN crm_mall_members m ON m.member_id=o.member_id " +
                "LEFT JOIN LATERAL (SELECT c0.id,c0.name,c0.sensitive FROM crm_customers c0 " +
                "WHERE c0.id=o.customer_id OR (o.customer_id IS NULL AND o.member_id IS NOT NULL " +
                "AND (c0.linked_mall_member_id=o.member_id OR c0.id=m.verified_customer_id)) LIMIT 1) oc ON true";
    }

    private String orderSelect() {
        return "SELECT o.id,o.order_number,o.product_summary,o.amount_fen,o.status,o.ordered_at,o.paid_at," +
                "o.member_id,o.user_name AS member_name,oc.id AS customer_id," +
                "oc.name AS customer_name,o.import_batch_id,o.paid_amount_fen,o.payment_status," + CrmService.ORDER_DETAILS + orderFrom();
    }

    private RowMapper<MallOrderRowDto> orderMapper() {
        boolean sensitive = context.require().hasPermission("crm:sensitive:read");
        return (rs, i) -> new MallOrderRowDto(rs.getLong("id"), rs.getString("order_number"),
                rs.getString("product_summary"), rs.getLong("amount_fen"), rs.getString("status"),
                rs.getObject("ordered_at", OffsetDateTime.class),
                rs.getObject("paid_at", OffsetDateTime.class), rs.getString("member_id"),
                rs.getString("member_name"), nullableLong(rs, "customer_id"),
                rs.getString("customer_name"), nullableLong(rs, "import_batch_id"), nullableLong(rs,"paid_amount_fen"),
                rs.getString("payment_status"), CrmService.orderFields(rs, sensitive));
    }

    private MallOrderRowDto orderRow(Long orderId) {
        return jdbc.queryForObject(orderSelect() + " WHERE o.id=?", orderMapper(), orderId);
    }

    private RowMapper<ImportBatchDto> batchMapper() {
        return (rs, i) -> new ImportBatchDto(rs.getLong("id"), rs.getString("file_name"),
                rs.getString("status"), rs.getLong("version"), rs.getInt("total_count"),
                rs.getInt("ready_count"), rs.getInt("duplicate_count"), rs.getInt("invalid_count"),
                rs.getInt("unmatched_count"), rs.getInt("imported_count"), null);
    }

    private ImportBatchDto loadBatch(Long batchId) {
        return loadBatch(batchId, null);
    }

    private ImportBatchDto loadBatch(Long batchId, ImportLinkedRowDto linkedRow) {
        List<ImportBatchDto> rows = jdbc.query("SELECT b.* FROM crm_mall_import_batches b WHERE b.id=? AND b.operator_id=?",
                batchMapper(), batchId, context.require().id());
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        CrmService.Scope scope = crm.customerScope(context.require(), "c");
        List<Object> args = new ArrayList<>(List.of(batchId));
        args.addAll(scope.args());
        if (Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM crm_mall_import_rows r " +
                "JOIN crm_customers c ON c.id=r.customer_id WHERE r.batch_id=? AND NOT (" + scope.sql() + "))",
                Boolean.class, args.toArray()))) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        ImportBatchDto batch = rows.get(0);
        return new ImportBatchDto(batch.id(), batch.fileName(), batch.status(), batch.version(),
                batch.total(), batch.ready(), batch.duplicate(), batch.invalid(), batch.unmatched(),
                batch.imported(), linkedRow);
    }

    private BatchState lockBatch(Long batchId) {
        return jdbc.query("SELECT id,status,version FROM crm_mall_import_batches WHERE id=? AND operator_id=? FOR UPDATE",
                (rs, i) -> new BatchState(rs.getLong("id"), rs.getString("status"), rs.getLong("version")),
                batchId, context.require().id()).stream().findFirst()
                .orElseThrow(() -> new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE));
    }

    private ImportRowState requireRow(Long batchId, Long rowId) {
        return jdbc.query("SELECT id,source_row_number,order_number,customer_id,parsed_data,status " +
                        "FROM crm_mall_import_rows WHERE id=? AND batch_id=?", (rs, i) ->
                        new ImportRowState(rs.getLong("id"), rs.getInt("source_row_number"),
                                rs.getString("order_number"), nullableLong(rs, "customer_id"),
                                rs.getString("parsed_data"), rs.getString("status")), rowId, batchId)
                .stream().findFirst()
                .orElseThrow(() -> new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE));
    }

    private void requireOrderAccess(Long orderId, CurrentUser user) {
        List<Long> owners = jdbc.queryForList("SELECT oc.id " + orderFrom() + " WHERE o.id=?", Long.class, orderId);
        if (owners.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        if (owners.get(0) != null) crm.requireVisibleCustomer(owners.get(0), user);
        else crm.requireAdminWeb(user);
    }

    private ImportRowDto rowDto(ResultSet rs) throws SQLException {
        JsonNode parsed = parseObject(rs.getString("parsed_data"));
        String status = rs.getString("status");
        if (!ROW_STATUSES.contains(status)) status = "UNMATCHED";
        String message = switch (status) {
            case "INVALID" -> firstError(rs.getString("validation_errors"));
            case "DUPLICATE" -> "订单号已存在或文件内重复，导入时跳过";
            case "IMPORTED" -> "已导入";
            case "READY" -> "";
            default -> "待关联客户";
        };
        return new ImportRowDto(rs.getLong("id"), rs.getInt("source_row_number"),
                defaultText(rs.getString("order_number"), ""),
                defaultText(text(parsed, "memberName"), ""), rs.getString("member_note"),
                nullableLong(rs, "customer_id"), rs.getString("customer_name"),
                nullableLongValue(parsed, "paidAmountFen"), status, message,
                defaultText(rs.getString("match_type"), "NONE"), stringList(rs.getString("match_reasons")));
    }

    private String firstError(String raw) {
        List<String> errors = stringList(raw);
        return errors.isEmpty() ? "数据异常" : errors.get(0);
    }

    private List<String> stringList(String raw) {
        if (raw == null || raw.isBlank()) return List.of();
        try {
            JsonNode node = json.readTree(raw);
            List<String> values = new ArrayList<>();
            if (node != null && node.isArray()) {
                for (JsonNode item : node) {
                    if (item.isTextual() && !item.asText().isBlank()) values.add(item.asText());
                }
            }
            return values;
        } catch (JsonProcessingException exception) {
            return List.of();
        }
    }

    // =====================================================
    // 通用辅助
    // =====================================================

    private CurrentUser require(String permission) {
        CurrentUser user = context.require();
        if (!MALL_READ.equals(permission)) crm.requireAdminWeb(user);
        if (!user.hasPermission(permission)) throw new BusinessException(ErrorCode.FORBIDDEN);
        return user;
    }

    private Map<String, Integer> headerIndex(XlsxReader.Row header) {
        Map<String, Integer> index = new LinkedHashMap<>();
        for (int i = 0; i < header.cells().size(); i++) {
            String value = header.cell(i);
            if (value == null) continue;
            String clean = value.replace("\uFEFF", "").trim();
            if (!clean.isEmpty() && index.putIfAbsent(clean, i) != null) invalid("模板列重复：" + clean);
        }
        return index;
    }

    private static String value(XlsxReader.Row row, Map<String, Integer> header, String name) {
        Integer column = header.get(name);
        return column == null ? "" : row.cell(column);
    }

    private static String textValue(Map<String, String> raw, String name) {
        String value = raw.get(name);
        return value == null ? "" : value.trim();
    }

    private static Long parseMoneyFen(String raw) {
        String clean = raw == null ? "" : raw.trim()
                .replace(",", "").replace("，", "").replace("¥", "").replace("￥", "").replace(" ", "");
        if (clean.isEmpty()) return null;
        try {
            BigDecimal value = new BigDecimal(clean);
            if (value.signum() < 0) return null;
            return value.movePointRight(2).setScale(0, RoundingMode.HALF_UP).longValueExact();
        } catch (RuntimeException exception) {
            return null;
        }
    }

    private static OffsetDateTime parseOrderedAt(String raw) {
        String clean = raw == null ? "" : raw.trim();
        if (clean.isEmpty()) return null;
        if (clean.matches("\\d+(\\.\\d+)?")) {
            try {
                double serial = Double.parseDouble(clean);
                if (serial > 1 && serial < 200000) {
                    long seconds = Math.round(serial * 86400d);
                    return LocalDateTime.of(1899, 12, 30, 0, 0).plusSeconds(seconds).atOffset(BEIJING);
                }
            } catch (NumberFormatException ignored) {
                return null;
            }
        }
        String normalized = clean.replace('/', '-').replace('T', ' ');
        if (normalized.length() > 19) normalized = normalized.substring(0, 19);
        try {
            TemporalAccessor parsed = FLEXIBLE_TIME.parseBest(normalized,
                    LocalDateTime::from, LocalDate::from);
            if (parsed instanceof LocalDateTime dateTime) return dateTime.atOffset(BEIJING);
            return ((LocalDate) parsed).atStartOfDay().atOffset(BEIJING);
        } catch (DateTimeParseException exception) {
            return null;
        }
    }

    private static Boolean parseLinked(String value) {
        if (value == null || value.isBlank()) return null;
        String clean = value.trim().toLowerCase(Locale.ROOT);
        if ("true".equals(clean)) return true;
        if ("false".equals(clean)) return false;
        invalid("linked 仅支持 true 或 false");
        return null;
    }

    private String writeJson(Object value) {
        try {
            return json.writeValueAsString(value);
        } catch (JsonProcessingException exception) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        }
    }

    private String reasonJson(List<String> reasons) {
        return writeJson(reasons);
    }

    private JsonNode parseObject(String raw) {
        if (raw == null || raw.isBlank()) return json.createObjectNode();
        try {
            JsonNode node = json.readTree(raw);
            return node == null ? json.createObjectNode() : node;
        } catch (JsonProcessingException exception) {
            return json.createObjectNode();
        }
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.get(field);
        return value == null || value.isNull() ? null : value.asText();
    }

    private static Long nullableLongValue(JsonNode node, String field) {
        JsonNode value = node.get(field);
        if (value == null || value.isNull()) return null;
        if (value.isNumber()) return value.asLong();
        try {
            return Long.parseLong(value.asText().trim());
        } catch (NumberFormatException exception) {
            return null;
        }
    }

    private static OffsetDateTime offset(JsonNode node, String field) {
        String value = text(node, field);
        if (value == null || value.isBlank()) return null;
        try {
            return OffsetDateTime.parse(value);
        } catch (DateTimeParseException exception) {
            return null;
        }
    }

    private static String defaultText(String value, String fallback) {
        return value == null || value.isBlank() ? fallback : value;
    }

    private static boolean blankText(String value) {
        return value == null || value.isBlank();
    }

    private static Long nullableLong(ResultSet rs, String column) throws SQLException {
        return rs.getObject(column) == null ? null : rs.getLong(column);
    }

    private static String safeFileName(String original) {
        String value = original == null ? "" : original.replace('\\', '/');
        value = value.substring(value.lastIndexOf('/') + 1).trim();
        if (value.isEmpty() || value.length() > 255 || value.chars().anyMatch(c -> c < 32))
            invalid("文件名非法");
        return value;
    }

    private static String batchNo() {
        return "IMP" + LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMddHHmmssSSS"))
                + String.format(Locale.ROOT, "%03d", (int) (Math.random() * 1000));
    }

    private static String sha256(byte[] content) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] hash = digest.digest(content);
            StringBuilder builder = new StringBuilder(hash.length * 2);
            for (byte value : hash) builder.append(String.format(Locale.ROOT, "%02x", value));
            return builder.toString();
        } catch (NoSuchAlgorithmException exception) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        }
    }

    private static void invalid(String message) {
        throw new BusinessException(ErrorCode.VALIDATION_FAILED, message);
    }

    private record ParsedRow(int rowNumber, String orderNumber, List<String> errors,
            Map<String, String> raw, Map<String, Object> parsed, String status) {
    }
    private record ParsedFile(List<ParsedRow> rows) {
    }
    private record BatchState(Long id, String status, long version) {
    }
    private record OrderLinkRow(Long id, Long customerId, String orderNumber) {
    }
    private record ImportRowState(Long id, int sourceRowNumber, String orderNumber, Long customerId,
            String parsedData, String status) {
    }
}
