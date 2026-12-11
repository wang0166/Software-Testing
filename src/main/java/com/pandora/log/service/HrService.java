package com.pandora.log.service;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.common.PageQuery;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.CrmDtos.ActivityDto;
import com.pandora.log.dto.CrmDtos.CreateEmployeeArchiveRequest;
import com.pandora.log.dto.CrmDtos.EmployeeArchiveDto;
import com.pandora.log.dto.CrmDtos.ContractFileDto;
import com.pandora.log.security.CurrentUserContext;
import com.pandora.log.service.CrmService.Scope;

@Service
public class HrService {
    private static final Set<String> EMPLOYEE_ROLES =
            Set.of("FOUNDER", "DEPT_MANAGER", "TEAM_LEADER", "EMPLOYEE");
    private final JdbcTemplate jdbc;
    private final CurrentUserContext context;
    private final AuditTrail audit;
    private final CrmService crm;
    private final ContractLinkSigner links;

    public HrService(JdbcTemplate jdbc, CurrentUserContext context, AuditTrail audit,
            CrmService crm, ContractLinkSigner links) {
        this.jdbc = jdbc;
        this.context = context;
        this.audit = audit;
        this.crm = crm;
        this.links = links;
    }

    public PageResult<EmployeeArchiveDto> employees(String keyword, Long departmentId, String role,
            Integer contractExpiringDays, Integer page, Integer size) {
        CurrentUser user = require("hr:read");
        PageQuery pq = PageQuery.of(page, size);
        Scope scope = employeeScope(user, "u");
        StringBuilder where = new StringBuilder(" WHERE u.role_code<>'ADMIN' AND ").append(scope.sql());
        List<Object> args = new ArrayList<>(scope.args());
        if (keyword != null && !keyword.isBlank()) {
            where.append(" AND (u.real_name ILIKE ? OR u.username ILIKE ? OR COALESCE(p.duty,'') ILIKE ? OR COALESCE(d.name,'') ILIKE ?)");
            String pattern = "%" + keyword.trim() + "%";
            args.add(pattern);
            args.add(pattern);
            args.add(pattern);
            args.add(pattern);
        }
        if (departmentId != null) {
            where.append(" AND u.department_id=?");
            args.add(departmentId);
        }
        if (role != null && !role.isBlank()) {
            String value = role.trim().toUpperCase();
            if (!EMPLOYEE_ROLES.contains(value)) invalid("role 非法");
            where.append(" AND u.role_code=?");
            args.add(value);
        }
        if (contractExpiringDays != null) {
            int days = Math.max(0, Math.min(contractExpiringDays, 365));
            where.append(" AND u.status='ACTIVE' AND p.contract_end BETWEEN CURRENT_DATE AND CURRENT_DATE+?");
            args.add(days);
        }
        String from = " FROM users u LEFT JOIN departments d ON d.id=u.department_id " +
                "LEFT JOIN hr_employee_profiles p ON p.user_id=u.id " +
                "LEFT JOIN LATERAL (SELECT archive_status FROM hr_contract_files f " +
                "WHERE f.employee_id=u.id ORDER BY uploaded_at DESC,id DESC LIMIT 1) cf ON true";
        Long total = jdbc.queryForObject("SELECT COUNT(*)" + from + where, Long.class, args.toArray());
        List<Object> pageArgs = new ArrayList<>(args);
        pageArgs.add(pq.size());
        pageArgs.add(pq.offset());
        List<EmployeeArchiveDto> rows = jdbc.query(
                "SELECT u.id,u.department_id,u.real_name,d.name AS department_name,u.role_code,u.status," +
                        "COALESCE(p.duty,'') AS duty,p.contract_end," +
                        "COALESCE(cf.archive_status,'MISSING') AS contract_archive_status" +
                        from + where + " ORDER BY u.id LIMIT ? OFFSET ?",
                (rs, i) -> employeeDto(rs, user), pageArgs.toArray());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), rows);
    }

    @Transactional
    public EmployeeArchiveDto createEmployee(CreateEmployeeArchiveRequest request) {
        CurrentUser user = require("hr:write");
        if (request == null) invalid("员工档案不能为空");
        String duty = request.duty() == null ? "" : request.duty().trim();
        if (duty.isEmpty() || duty.length() > 500) invalid("岗位职责不能为空且不能超过 500 字");
        Long userId = resolveUser(request);
        jdbc.update("INSERT INTO hr_employee_profiles(user_id,duty,contract_end,updated_by) " +
                "VALUES (?,?,?,?) ON CONFLICT(user_id) DO UPDATE SET duty=EXCLUDED.duty," +
                "contract_end=EXCLUDED.contract_end," +
                "updated_by=EXCLUDED.updated_by,updated_at=now()",
                userId, duty, request.contractEnd(), user.id());
        audit.success("维护员工档案", "HR_EMPLOYEE", userId, AuditTrail.USER,
                "更新人员档案元数据", List.of());
        return requireEmployee(userId, user);
    }

    public List<ActivityDto> employeeActivities(Long employeeId) {
        CurrentUser user = require("hr:read");
        requireEmployee(employeeId, user);
        if (!user.hasPermission("crm:read")) return List.of();
        Scope customerScope = crm.customerScope(user, "c");
        List<Object> args = new ArrayList<>();
        args.add(employeeId);
        args.addAll(customerScope.args());
        List<Long> ids = jdbc.queryForList(
                "SELECT a.id FROM crm_activities a JOIN crm_activity_participants p ON p.activity_id=a.id " +
                        "JOIN crm_customers c ON c.id=a.customer_id WHERE p.employee_id=? AND " +
                        customerScope.sql() + " ORDER BY a.activity_date DESC,a.id DESC",
                Long.class, args.toArray());
        if (ids.isEmpty()) return List.of();
        String marks = String.join(",", Collections.nCopies(ids.size(), "?"));
        return crm.loadActivities("a.id IN (" + marks + ")", ids.toArray());
    }

    public PageResult<ContractFileDto> contracts(Long employeeId, Integer page, Integer size) {
        CurrentUser user = require("hr:contract:read");
        requireEmployee(employeeId, user);
        PageQuery pq = PageQuery.of(page, size);
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM hr_contract_files WHERE employee_id=?",
                Long.class, employeeId);
        List<ContractFileDto> items = jdbc.query(contractSelect() +
                        "WHERE f.employee_id=? ORDER BY f.uploaded_at DESC,f.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> contractDto(employeeId, rs),
                employeeId, pq.size(), pq.offset());
        return new PageResult<>(total == null ? 0 : total, pq.page(), pq.size(), items);
    }

    @Transactional
    public ContractFileDto uploadContract(Long employeeId, MultipartFile file) {
        CurrentUser user = require("hr:write");
        if (!user.hasPermission("hr:contract:read")) throw new BusinessException(ErrorCode.FORBIDDEN);
        requireEmployee(employeeId, user);
        if (file == null || file.isEmpty() || file.getSize() > 15L * 1024 * 1024) invalid("合同文件不能为空且不能超过15MB");
        String filename = file.getOriginalFilename();
        filename = filename == null ? "" : filename.replace('\\', '/');
        filename = filename.substring(filename.lastIndexOf('/') + 1);
        if (filename.isBlank() || filename.length() > 255 || filename.chars().anyMatch(c -> c < 32)) invalid("文件名非法");
        String ext = filename.substring(filename.lastIndexOf('.') + 1).toLowerCase(java.util.Locale.ROOT);
        String mime = switch (ext) {
            case "pdf" -> "application/pdf";
            case "doc" -> "application/msword";
            case "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
            case "jpg", "jpeg" -> "image/jpeg";
            case "png" -> "image/png";
            default -> null;
        };
        if (mime == null) invalid("仅支持 PDF、DOC、DOCX、JPG、JPEG、PNG");
        byte[] bytes;
        try { bytes = file.getBytes(); } catch (IOException ex) { throw new BusinessException(ErrorCode.VALIDATION_FAILED, "文件读取失败"); }
        if (bytes.length == 0 || bytes.length > 15L * 1024 * 1024) invalid("合同文件不能为空且不能超过15MB");
        // Validate signatures; client-supplied MIME and extension alone are untrusted.
        boolean signature = switch (ext) {
            case "pdf" -> starts(bytes, new byte[]{'%', 'P', 'D', 'F', '-'});
            case "doc" -> starts(bytes, new byte[]{(byte)0xD0,(byte)0xCF,0x11,(byte)0xE0});
            case "docx" -> starts(bytes, new byte[]{'P','K',3,4});
            case "jpg", "jpeg" -> starts(bytes, new byte[]{(byte)0xFF,(byte)0xD8,(byte)0xFF});
            case "png" -> starts(bytes, new byte[]{(byte)0x89,'P','N','G',13,10,26,10});
            default -> false;
        };
        if (!signature) invalid("文件内容与格式不匹配");
        Long id = jdbc.queryForObject("INSERT INTO hr_contract_files(employee_id,file_name,content_type," +
                        "content,uploaded_by,archive_status) VALUES (?,?,?,?,?,'PENDING') RETURNING id", Long.class,
                employeeId, filename, mime, bytes, user.id());
        jdbc.update("INSERT INTO hr_employee_profiles(user_id,contract_archive_status,updated_by) " +
                "VALUES (?,'PENDING',?) ON CONFLICT(user_id) DO UPDATE SET " +
                "contract_archive_status='PENDING',updated_by=EXCLUDED.updated_by,updated_at=now()",
                employeeId, user.id());
        audit.success("提交员工合同", "HR_EMPLOYEE", employeeId, AuditTrail.USER, "合同材料待审核", List.of());
        return contract(employeeId, id);
    }

    public record ContractReviewRequest(Long version, String decision, String reason) {}

    public PageResult<ContractFileDto> pendingContracts(Integer page, Integer size) {
        CurrentUser user = require("hr:contract:review");
        PageQuery pq = PageQuery.of(page, size);
        Scope scope = employeeScope(user, "e");
        Long total = jdbc.queryForObject("SELECT COUNT(*) FROM hr_contract_files f JOIN users e " +
                "ON e.id=f.employee_id WHERE f.archive_status='PENDING' AND " + scope.sql(),
                Long.class, scope.args().toArray());
        List<Object> args = new ArrayList<>(scope.args());
        args.add(pq.size()); args.add(pq.offset());
        List<ContractFileDto> items = jdbc.query(contractSelect() + "JOIN users e ON e.id=f.employee_id " +
                "WHERE f.archive_status='PENDING' AND " + scope.sql() +
                " ORDER BY f.uploaded_at DESC,f.id DESC LIMIT ? OFFSET ?",
                (rs, i) -> contractDto(rs.getLong("employee_id"), rs), args.toArray());
        return new PageResult<>(total, pq.page(), pq.size(), items);
    }

    @Transactional
    public ContractFileDto reviewContract(Long employeeId, Long fileId, ContractReviewRequest request) {
        CurrentUser user = require("hr:contract:review");
        requireEmployee(employeeId, user);
        if (request == null || request.version() == null || request.version() < 0 ||
                request.decision() == null || !Set.of("APPROVE", "REJECT").contains(request.decision()))
            invalid("审核参数非法");
        String note = request.reason() == null ? "" : request.reason().trim();
        if (note.length() > 1000 || ("REJECT".equals(request.decision()) && note.isEmpty()))
            invalid("请填写有效审核意见");
        List<ContractFileDto> rows = jdbc.query(contractSelect() +
                        "WHERE f.id=? AND f.employee_id=? FOR UPDATE OF f",
                (rs, i) -> contractDto(employeeId, rs), fileId, employeeId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        ContractFileDto current = rows.get(0);
        if (!"PENDING".equals(current.status()) || current.version() != request.version())
            throw new BusinessException(ErrorCode.DATA_CONFLICT);
        if (current.uploadedBy().equals(user.id())) throw new BusinessException(ErrorCode.FORBIDDEN);
        String status = "APPROVE".equals(request.decision()) ? "ARCHIVED" : "SUPPLEMENT_REQUIRED";
        jdbc.update("UPDATE hr_contract_files SET archive_status=?,reviewed_by=?,reviewed_at=now()," +
                "review_note=?,version=version+1 WHERE id=?", status, user.id(), note, fileId);
        jdbc.update("UPDATE hr_employee_profiles SET contract_archive_status=?,updated_by=?,updated_at=now() " +
                "WHERE user_id=?", status, user.id(), employeeId);
        audit.success("审核员工合同", "HR_EMPLOYEE", employeeId, AuditTrail.USER,
                "合同材料" + status, List.of());
        return contract(employeeId, fileId);
    }

    public ContractContent contractContent(Long employeeId, Long fileId) {
        return contractContentForUser(employeeId, fileId, require("hr:contract:read"));
    }

    public ContractContent contractContentForUser(Long employeeId, Long fileId, CurrentUser user) {
        if (!user.hasPermission("hr:contract:read")) throw new BusinessException(ErrorCode.FORBIDDEN);
        requireEmployee(employeeId, user);
        List<ContractContent> rows = jdbc.query("SELECT content_type,content FROM hr_contract_files " +
                        "WHERE id=? AND employee_id=?",
                (rs, i) -> new ContractContent(rs.getString(1), rs.getBytes(2)), fileId, employeeId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return rows.get(0);
    }

    private String contractSelect() {
        return "SELECT f.*,u.real_name uploaded_by_name,v.real_name reviewed_by_name " +
                "FROM hr_contract_files f JOIN users u ON u.id=f.uploaded_by " +
                "LEFT JOIN users v ON v.id=f.reviewed_by ";
    }

    private ContractFileDto contract(Long employeeId, Long id) {
        List<ContractFileDto> rows = jdbc.query(contractSelect() + "WHERE f.id=? AND f.employee_id=?",
                (rs, i) -> contractDto(employeeId, rs), id, employeeId);
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return rows.get(0);
    }

    private ContractFileDto contractDto(Long employeeId, java.sql.ResultSet rs) throws java.sql.SQLException {
        Long id = rs.getLong("id");
        String url = "/api/hr/employees/" + employeeId + "/contracts/" + id + "/content";
        String status = rs.getString("archive_status");
        return new ContractFileDto(id, rs.getString("file_name"),
                rs.getObject("uploaded_at", OffsetDateTime.class), status, url,
                employeeId, rs.getString("content_type"), status,
                links.url(employeeId, id, context.require().id()),
                rs.getLong("uploaded_by"), rs.getString("uploaded_by_name"),
                rs.getObject("reviewed_by") == null ? null : rs.getLong("reviewed_by"),
                rs.getString("reviewed_by_name"), rs.getObject("reviewed_at", OffsetDateTime.class),
                rs.getString("review_note"), rs.getLong("version"));
    }

    private static boolean starts(byte[] bytes, byte[] prefix) {
        if (bytes.length < prefix.length) return false;
        for (int i = 0; i < prefix.length; i++) if (bytes[i] != prefix[i]) return false;
        return true;
    }

    public record ContractContent(String contentType, byte[] bytes) {}

    private EmployeeArchiveDto requireEmployee(Long id, CurrentUser user) {
        Scope scope = employeeScope(user, "u");
        List<Object> args = new ArrayList<>();
        args.add(id);
        args.addAll(scope.args());
        List<EmployeeArchiveDto> rows = jdbc.query(
                "SELECT u.id,u.department_id,u.real_name,d.name AS department_name,u.role_code,u.status," +
                        "COALESCE(p.duty,'') AS duty,p.contract_end," +
                        "COALESCE(cf.archive_status,'MISSING') AS contract_archive_status " +
                        "FROM users u LEFT JOIN departments d ON d.id=u.department_id " +
                        "LEFT JOIN hr_employee_profiles p ON p.user_id=u.id " +
                        "LEFT JOIN LATERAL (SELECT archive_status FROM hr_contract_files f " +
                        "WHERE f.employee_id=u.id ORDER BY uploaded_at DESC,id DESC LIMIT 1) cf ON true " +
                        "WHERE u.id=? AND u.role_code<>'ADMIN' AND " + scope.sql(),
                (rs, i) -> employeeDto(rs, user), args.toArray());
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return rows.get(0);
    }

    private EmployeeArchiveDto employeeDto(java.sql.ResultSet rs, CurrentUser viewer)
            throws java.sql.SQLException {
        boolean contractDates = viewer.hasPermission("hr:contract-alert:read") ||
                viewer.hasPermission("hr:contract:read");
        boolean contractArchive = viewer.hasPermission("hr:contract:read");
        return new EmployeeArchiveDto(rs.getLong("id"), nullableLong(rs, "department_id"),
                rs.getString("real_name"), rs.getString("department_name"), rs.getString("duty"),
                rs.getString("role_code"), rs.getString("status"),
                contractDates ? rs.getObject("contract_end", LocalDate.class) : null,
                contractArchive ? rs.getString("contract_archive_status") : "RESTRICTED");
    }

    private Scope employeeScope(CurrentUser user, String alias) {
        if ("FOUNDER".equals(user.roleCode()) || user.hasPermission("hr:all:read")) {
            return new Scope("TRUE", List.of());
        }
        if ("DEPT_MANAGER".equals(user.roleCode())) {
            return new Scope(alias + ".department_id=?", List.of(user.departmentId()));
        }
        return new Scope(alias + ".id=?", List.of(user.id()));
    }

    private Long resolveUser(CreateEmployeeArchiveRequest request) {
        if (request.userId() != null) {
            if (!Boolean.TRUE.equals(jdbc.queryForObject(
                    "SELECT EXISTS(SELECT 1 FROM users WHERE id=? AND role_code<>'ADMIN')",
                    Boolean.class, request.userId()))) invalid("员工账号不存在");
            return request.userId();
        }
        String name = request.name() == null ? "" : request.name().trim();
        String department = request.department() == null ? "" : request.department().trim();
        if (name.isEmpty() || department.isEmpty()) invalid("请指定 userId，或提供唯一的姓名和部门");
        List<Long> ids = jdbc.queryForList(
                "SELECT u.id FROM users u JOIN departments d ON d.id=u.department_id " +
                        "WHERE u.real_name=? AND d.name=? AND u.role_code<>'ADMIN'",
                Long.class, name, department);
        if (ids.size() != 1) invalid("姓名和部门不能唯一定位现有员工账号");
        return ids.get(0);
    }

    private CurrentUser require(String permission) {
        CurrentUser user = context.require();
        if (!user.hasPermission(permission)) throw new BusinessException(ErrorCode.FORBIDDEN);
        return user;
    }

    private static Long nullableLong(java.sql.ResultSet rs, String column) throws java.sql.SQLException {
        return rs.getObject(column) == null ? null : rs.getLong(column);
    }

    private static void invalid(String message) {
        throw new BusinessException(ErrorCode.VALIDATION_FAILED, message);
    }
}
