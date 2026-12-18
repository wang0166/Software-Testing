package com.pandora.log.service;

import java.sql.Timestamp;
import java.util.List;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import com.pandora.log.common.*;
import com.pandora.log.security.CurrentUserContext;

@Service
public class EmployeeHandoverService {
    public record Batch(Long id, Long originalUserId, Long recipientId, String status) {}
    public record Item(String itemType, Long itemId) {}
    private final JdbcTemplate jdbc;
    private final AdminSupport admin;
    private final CurrentUserContext context;

    public EmployeeHandoverService(JdbcTemplate jdbc, AdminSupport admin, CurrentUserContext context) {
        this.jdbc = jdbc;
        this.admin = admin;
        this.context = context;
    }

    @Transactional
    public Batch initiate(Long originalId, Long recipientId) {
        CurrentUser actor = admin.require("user:manage");
        admin.lock();
        if (recipientId == null || originalId.equals(recipientId)) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "请选择不同的接收人");
        }
        Boolean valid = jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM users o " +
                "JOIN departments od ON od.id=o.department_id " +
                "JOIN users r ON r.id=? " +
                "LEFT JOIN departments rd ON rd.id=r.department_id " +
                "WHERE o.id=? AND o.status='ACTIVE' AND o.role_code NOT IN ('ADMIN','FOUNDER') " +
                "AND r.status='ACTIVE' AND r.role_code NOT IN ('ADMIN') " +
                "AND (rd.company_id=od.company_id OR r.id=(SELECT founder_id FROM companies " +
                "WHERE id=od.company_id)))", Boolean.class, recipientId, originalId);
        if (!Boolean.TRUE.equals(valid)) throw new BusinessException(ErrorCode.VALIDATION_FAILED, "交接人员无效");
        if (hasPending(originalId)) throw new BusinessException(ErrorCode.DATA_CONFLICT, "已有待确认交接");
        if (hasCompleted(originalId)) throw new BusinessException(ErrorCode.DATA_CONFLICT, "该员工已完成交接");
        Long id = jdbc.queryForObject("INSERT INTO employee_handover_batches" +
                "(original_user_id,recipient_id,initiated_by) VALUES (?,?,?) RETURNING id",
                Long.class, originalId, recipientId, actor.id());
        admin.audit("发起员工交接", "EMPLOYEE_HANDOVER", id);
        return get(id);
    }

    public Batch get(Long id) {
        CurrentUser user = context.require();
        List<Batch> rows = jdbc.query("SELECT id,original_user_id,recipient_id,status " +
                "FROM employee_handover_batches WHERE id=? AND (recipient_id=? OR ? IN " +
                "(SELECT id FROM users WHERE role_code='ADMIN'))", (rs, n) ->
                new Batch(rs.getLong(1), rs.getLong(2), rs.getLong(3), rs.getString(4)),
                id, user.id(), user.id());
        if (rows.isEmpty()) throw new BusinessException(ErrorCode.TASK_ACCESS_DENIED);
        return rows.get(0);
    }

    public boolean hasPending(Long originalId) {
        return Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM employee_handover_batches " +
                "WHERE original_user_id=? AND status='PENDING')", Boolean.class, originalId));
    }

    public List<Item> items(Long id) {
        get(id); // Only the administrator and designated recipient can inspect provenance.
        return jdbc.query("SELECT item_type,item_id FROM employee_handover_items WHERE batch_id=? " +
                "ORDER BY item_type,item_id", (rs, n) -> new Item(rs.getString(1), rs.getLong(2)), id);
    }

    public boolean hasCompleted(Long originalId) {
        return Boolean.TRUE.equals(jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM employee_handover_batches " +
                "WHERE original_user_id=? AND status='COMPLETED')", Boolean.class, originalId));
    }

    @Transactional
    public Batch confirm(Long id) {
        CurrentUser user = context.require();
        List<Batch> rows = jdbc.query("SELECT id,original_user_id,recipient_id,status " +
                "FROM employee_handover_batches WHERE id=? FOR UPDATE", (rs, n) ->
                new Batch(rs.getLong(1), rs.getLong(2), rs.getLong(3), rs.getString(4)), id);
        if (rows.isEmpty() || !rows.get(0).recipientId().equals(user.id()))
            throw new BusinessException(ErrorCode.TASK_ACCESS_DENIED);
        Batch batch = rows.get(0);
        if (!"PENDING".equals(batch.status())) throw new BusinessException(ErrorCode.HANDOVER_ALREADY_COMPLETED);
        Long old = batch.originalUserId(), recipient = batch.recipientId();
        Boolean active = jdbc.queryForObject("SELECT status='ACTIVE' FROM users WHERE id=?", Boolean.class, recipient);
        if (!Boolean.TRUE.equals(active)) throw new BusinessException(ErrorCode.HANDOVER_ASSIGNEE_CONFLICT);
        Boolean duplicate = jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM task_assignments a " +
                "JOIN task_assignments x ON x.task_id=a.task_id AND x.assignee_id=? " +
                "WHERE a.assignee_id=? AND a.execution_status<>'COMPLETED')", Boolean.class, recipient, old);
        if (Boolean.TRUE.equals(duplicate)) throw new BusinessException(ErrorCode.HANDOVER_ASSIGNEE_CONFLICT,
                "接收人已持有其中一项任务，请管理员处理后重试");
        transfer(id, "TASK", "SELECT id FROM task_assignments WHERE assignee_id=? AND execution_status<>'COMPLETED'", old);
        // 原接收记录未单独设置截止时间时继承任务本身的截止时间，只写入新接收记录，不改父任务。
        jdbc.query("SELECT a.id,a.task_id,a.execution_status,COALESCE(a.deadline,t.deadline) AS deadline," +
                "p.progress_percent,p.note FROM task_assignments a JOIN tasks t ON t.id=a.task_id " +
                "LEFT JOIN LATERAL " +
                "(SELECT progress_percent,note FROM task_progress_updates WHERE assignment_id=a.id " +
                "ORDER BY created_at DESC,id DESC LIMIT 1) p ON true " +
                "WHERE a.assignee_id=? AND a.execution_status<>'COMPLETED' FOR UPDATE OF a", rs -> {
            Timestamp inheritedDeadline = rs.getTimestamp("deadline");
            Long newId = jdbc.queryForObject("INSERT INTO task_assignments" +
                    "(task_id,assignee_id,execution_status,review_status,deadline) " +
                    "VALUES (?,?,?,'NONE',?) RETURNING id", Long.class,
                    rs.getLong("task_id"), recipient, rs.getString("execution_status"),
                    inheritedDeadline);
            jdbc.update("INSERT INTO task_progress_updates(assignment_id,author_id,execution_status," +
                    "progress_percent,note) VALUES (?,?,?,?,?)", newId, user.id(),
                    rs.getString("execution_status"), rs.getObject("progress_percent") == null ? 0 :
                    rs.getInt("progress_percent"), "交接自原员工；" +
                    (rs.getString("note") == null ? "" : rs.getString("note")));
            jdbc.update("INSERT INTO task_handovers(original_user_id,original_assignment_id,status," +
                    "new_assignee_id,new_assignment_id,deadline,note,completed_by,completed_at) " +
                    "VALUES (?,?,'COMPLETED',?,?,?,'员工整批交接',?,now())",
                    old, rs.getLong("id"), recipient, newId, inheritedDeadline, user.id());
        }, old);
        transfer(id, "ISSUED_TASK", "SELECT t.id FROM tasks t WHERE t.sender_id=? " +
                "AND EXISTS(SELECT 1 FROM task_assignments a WHERE a.task_id=t.id " +
                "AND a.execution_status<>'COMPLETED')", old);
        jdbc.update("UPDATE tasks t SET sender_id=?,updated_at=now() WHERE sender_id=? " +
                "AND EXISTS(SELECT 1 FROM task_assignments a WHERE a.task_id=t.id " +
                "AND a.execution_status<>'COMPLETED')", recipient, old);
        transfer(id, "PERSONAL_TASK", "SELECT id FROM personal_tasks WHERE owner_id=? AND status<>'COMPLETED'", old);
        jdbc.update("UPDATE personal_tasks SET owner_id=?,updated_at=now() WHERE owner_id=? AND status<>'COMPLETED'", recipient, old);
        transfer(id, "DAILY_ITEM", "SELECT id FROM daily_items WHERE user_id=? AND completed=false", old);
        jdbc.update("UPDATE daily_items SET user_id=?,updated_at=now() WHERE user_id=? AND completed=false", recipient, old);
        transfer(id, "CRM_CUSTOMER", "SELECT id FROM crm_customers WHERE owner_id=?", old);
        jdbc.update("UPDATE crm_customers SET owner_id=?,updated_at=now() WHERE owner_id=?", recipient, old);
        transfer(id, "CRM_ACTIVITY", "SELECT id FROM crm_activities WHERE owner_id=? AND status NOT IN ('COMPLETED','CANCELLED')", old);
        jdbc.update("UPDATE crm_activities SET owner_id=?,updated_at=now() WHERE owner_id=? AND status NOT IN ('COMPLETED','CANCELLED')", recipient, old);
        jdbc.update("UPDATE employee_handover_batches SET status='COMPLETED',confirmed_at=now() WHERE id=?", id);
        admin.audit("确认员工交接", "EMPLOYEE_HANDOVER", id);
        return get(id);
    }

    private void transfer(Long batchId, String type, String query, Long originalId) {
        jdbc.update("INSERT INTO employee_handover_items(batch_id,item_type,item_id) " +
                "SELECT ?,?,source.id FROM (" + query + ") source", batchId, type, originalId);
    }
}
