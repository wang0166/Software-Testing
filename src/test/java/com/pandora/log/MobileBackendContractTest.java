package com.pandora.log;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import java.nio.charset.StandardCharsets;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.context.*;
import org.springframework.test.web.servlet.*;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.mock.web.MockMultipartFile;
import com.fasterxml.jackson.databind.*;
import com.pandora.log.security.TokenHashService;
import com.pandora.log.service.LogDeadlineService;
import com.pandora.log.support.EmbeddedPostgresSupport;

/** 新移动端契约通过真实 PostgreSQL 与 MVC 安全链验证，时间边界使用可控时钟。 */
@SpringBootTest
@AutoConfigureMockMvc
class MobileBackendContractTest extends EmbeddedPostgresSupport {
    private static final String URL=createDatabase("pandora_mobile_redesign_test");
    private static final String PASSWORD="contract-pass-123";
    private static final ZoneId ZONE=ZoneId.of("Asia/Shanghai");
    @DynamicPropertySource static void database(DynamicPropertyRegistry r) {
        r.add("spring.datasource.url",()->URL);r.add("spring.datasource.username",()->"postgres");r.add("spring.datasource.password",()->"");
        r.add("app.jwt.secret",()->"pandora-mobile-redesign-test-key-0123456789");
        r.add("app.admin.init-password",()->"");r.add("app.log-deadline-job.enabled",()->"false");
    }
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired JdbcTemplate jdbc;
    @Autowired PasswordEncoder passwords;
    @Autowired LogDeadlineService deadlines;
    @MockBean Clock clock;
    private volatile Instant instant;
    private LocalDate today;
    private long adminId, employeeId, leaderId, managerId, teamId, departmentId, otherId;
    private String admin,employee,leader,manager,other;

    @BeforeEach void fixtures() throws Exception {
        today=LocalDate.now(ZONE); at(today.atTime(21,59));
        when(clock.getZone()).thenReturn(ZONE);when(clock.instant()).thenAnswer(i->instant);
        when(clock.withZone(any(ZoneId.class))).thenAnswer(i->Clock.fixed(instant,i.getArgument(0)));
        jdbc.execute("TRUNCATE companies,users RESTART IDENTITY CASCADE");
        jdbc.execute("TRUNCATE operation_audits,password_request_limits RESTART IDENTITY");
        jdbc.update("UPDATE system_configs SET value='22:00' WHERE key='log_deadline'");
        adminId=user("admin","ADMIN",null,null);
        long company=jdbc.queryForObject("INSERT INTO companies(name) VALUES ('契约公司') RETURNING id",Long.class);
        departmentId=jdbc.queryForObject("INSERT INTO departments(name,company_id) VALUES ('研发部',?) RETURNING id",Long.class,company);
        teamId=jdbc.queryForObject("INSERT INTO teams(name,department_id) VALUES ('移动组',?) RETURNING id",Long.class,departmentId);
        leaderId=user("leader","TEAM_LEADER",departmentId,teamId);
        jdbc.update("UPDATE teams SET leader_id=? WHERE id=?",leaderId,teamId);
        managerId=user("manager","DEPT_MANAGER",departmentId,null);
        jdbc.update("UPDATE departments SET manager_id=? WHERE id=?",managerId,departmentId);
        employeeId=user("member","EMPLOYEE",departmentId,teamId);
        long otherDepartment=jdbc.queryForObject("INSERT INTO departments(name,company_id) VALUES ('其他部门',?) RETURNING id",Long.class,company);
        long otherTeam=jdbc.queryForObject("INSERT INTO teams(name,department_id) VALUES ('其他组',?) RETURNING id",Long.class,otherDepartment);
        otherId=user("other","EMPLOYEE",otherDepartment,otherTeam);
        admin=login("admin",PASSWORD).path("accessToken").asText();
        employee=login("member",PASSWORD).path("accessToken").asText();
        leader=login("leader",PASSWORD).path("accessToken").asText();
        manager=login("manager",PASSWORD).path("accessToken").asText();
        other=login("other",PASSWORD).path("accessToken").asText();
    }

    @Test void minuteTaskRoundTripsThroughAllReadViews() throws Exception {
        long id=ok(post("/api/tasks"),leader,task("2026-10-29T09:30:00","2026-10-29T17:45:00",employeeId)).path("taskId").asLong();
        assertThat(jdbc.queryForObject("SELECT start_date FROM tasks WHERE id=?",LocalDateTime.class,id)).isEqualTo(LocalDateTime.of(2026,10,29,9,30));
        for (String route:List.of("/api/tasks/dispatched","/api/tasks/"+id,"/api/tasks/received","/api/task-map")) {
            JsonNode data=ok(get(route),route.contains("received")||route.contains("task-map")?employee:leader,null);
            JsonNode item=data.has("items")?data.path("items").get(0):data;
            assertThat(item.path("startDate").asText()).startsWith("2026-10-29T09:30");
            assertThat(item.path("deadline").asText()).startsWith("2026-10-29T17:45");
        }
        JsonNode day=ok(get("/api/calendar?from=2026-10-29&to=2026-10-29"),employee,null).path("days").get(0);
        assertThat(day.path("taskCount").asInt()).isEqualTo(1);
    }
    @Test void invalidMinutesAndForeignRecipientsAreRejected() throws Exception {
        for (String end:List.of("2026-10-29T09:30:00","2026-10-29T08:30:00","2026-10-29T10:30:01","2026-02-30T10:30:00","2026-10-29T10:30:00+08:00")) {
            response(post("/api/tasks"),leader,task("2026-10-29T09:30:00",end,employeeId),400);
        }
        // 同公司跨部门允许派发；跨公司仍拒绝
        long foreignCompany=jdbc.queryForObject(
                "INSERT INTO companies(name) VALUES ('外部公司') RETURNING id",Long.class);
        long foreignDepartment=jdbc.queryForObject(
                "INSERT INTO departments(name,company_id) VALUES ('外部部门',?) RETURNING id",
                Long.class,foreignCompany);
        long foreignTeam=jdbc.queryForObject(
                "INSERT INTO teams(name,department_id) VALUES ('外部团队',?) RETURNING id",
                Long.class,foreignDepartment);
        long foreignId=user("outsider","EMPLOYEE",foreignDepartment,foreignTeam);
        response(post("/api/tasks"),leader,task("2026-10-29T09:30:00","2026-10-29T10:30:00",foreignId),403);
        // 派发给上级不能走直接派发，必须提交派发申请
        response(post("/api/tasks"),leader,task("2026-10-29T09:30:00","2026-10-29T10:30:00",managerId),409);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM tasks",Long.class)).isZero();
    }
    @Test void legacyDateRequestsStillCoverTheWholeDay() throws Exception {
        long id=ok(post("/api/tasks"),leader,task("2026-10-29","2026-10-29",employeeId)).path("taskId").asLong();
        assertThat(jdbc.queryForObject("SELECT deadline FROM tasks WHERE id=?",LocalDateTime.class,id)).isEqualTo(LocalDateTime.of(2026,10,29,23,59));
    }
    @Test void logMetadataAndCommentRolesAreEnforcedByServer() throws Exception {
        long id=ok(post("/api/logs"),employee,Map.of("content","真实日志")).path("id").asLong();
        JsonNode item=ok(get("/api/logs"),leader,null).path("items").get(0);
        assertThat(item.path("authorRole").asText()).isEqualTo("EMPLOYEE");
        assertThat(item.path("departmentId").asLong()).isEqualTo(departmentId);
        assertThat(item.path("departmentName").asText()).isEqualTo("研发部");
        assertThat(item.path("teamId").asLong()).isEqualTo(teamId);
        assertThat(item.path("teamName").asText()).isEqualTo("移动组");
        assertThat(ok(get("/api/logs"),other,null).path("total").asLong()).isZero();
        response(post("/api/logs/"+id+"/comments"),employee,Map.of("content","不能自行发起"),400);
        long comment=ok(post("/api/logs/"+id+"/comments"),leader,Map.of("content","上级点评")).path("id").asLong();
        long reply=ok(post("/api/logs/"+id+"/comments"),employee,Map.of("content","作者回复","parentId",comment)).path("id").asLong();
        response(post("/api/logs/"+id+"/comments"),employee,Map.of("content","不能回复自己","parentId",reply),400);
        response(post("/api/logs/"+id+"/comments"),leader,Map.of("content","上级只能发起","parentId",comment),400);
        response(get("/api/logs/"+id+"/comments"),other,null,403);
        response(get("/api/logs/"+id+"/comments"),admin,null,403);
        // 创始人可查看并点评全公司任何人的日志
        user("boss","FOUNDER",null,null);
        String founder=login("boss",PASSWORD).path("accessToken").asText();
        ok(post("/api/logs/"+id+"/comments"),founder,Map.of("content","创始人点评"));
        assertThat(ok(get("/api/logs/"+id+"/comments"),founder,null).size()).isEqualTo(3);
    }
    @Test void deadlineIsInclusiveAndSettlementIsIdempotent() throws Exception {
        long id=ok(post("/api/logs"),employee,Map.of("content","截止前草稿")).path("id").asLong();
        at(today.atTime(22,0));
        for (var route:List.of(put("/api/logs/"+id),post("/api/logs/"+id+"/submit"))) response(route,employee,Map.of("content","过期修改"),409);
        response(post("/api/logs"),other,Map.of("content","截止后新建"),409);
        assertThat(deadlines.settle()).isEqualTo(1);assertThat(deadlines.settle()).isZero();
        assertThat(jdbc.queryForObject("SELECT status FROM work_logs WHERE id=?",String.class,id)).isEqualTo("SUBMITTED");
        assertThat(ok(get("/api/stats/overview"),leader,null).path("submitted").asInt()).isEqualTo(1);
    }
    @Test void oldDraftCannotBeChangedAndRestartCatchesItUp() throws Exception {
        long old=jdbc.queryForObject("INSERT INTO work_logs(author_id,log_date,content) VALUES (?,?,'历史草稿') RETURNING id",Long.class,employeeId,today.minusDays(3));
        response(put("/api/logs/"+old),employee,Map.of("content","次日修改"),409);
        response(post("/api/logs/"+old+"/submit"),employee,Map.of(),409);
        long current=ok(post("/api/logs"),other,Map.of("content","今日草稿")).path("id").asLong();
        assertThat(deadlines.settle()).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT status FROM work_logs WHERE id=?",String.class,current)).isEqualTo("DRAFT");
    }
    @Test void logDateWindowAndAuditTraceAreExposedToWebAdmin() throws Exception {
        long yesterday=ok(post("/api/logs"),employee,Map.of("content","补写日志","logDate",today.minusDays(1).toString())).path("id").asLong();
        assertThat(jdbc.queryForObject("SELECT log_date FROM work_logs WHERE id=?",LocalDate.class,yesterday)).isEqualTo(today.minusDays(1));
        response(post("/api/logs"),employee,Map.of("content","超窗日志","logDate",today.minusDays(3).toString()),409);
        ok(put("/api/logs/"+yesterday),employee,Map.of("content","补写日志已修改"));

        JsonNode logs=ok(get("/api/audits").param("objectType","LOG"),admin,null);
        assertThat(logs.path("total").asInt()).isEqualTo(2);
        JsonNode update=ok(get("/api/audits").param("objectType","LOG").param("action","修改日志"),admin,null);
        JsonNode item=update.path("items").get(0);
        assertThat(item.path("objectType").asText()).isEqualTo("LOG");
        assertThat(item.path("objectId").asText()).isEqualTo(String.valueOf(yesterday));
        assertThat(item.path("source").asText()).isEqualTo("USER");
        assertThat(item.path("summary").asText()).contains("工作日志");
        JsonNode changes=ok(get("/api/audits/"+item.path("id").asLong()),admin,null).path("changes");
        assertThat(changes.get(0).path("field").asText()).isEqualTo("content");
        assertThat(changes.get(0).path("before").asText()).isEqualTo("原内容");
        response(get("/api/audits").param("objectType","USER"),admin,null,400);
    }
    @Test void authenticatedUserChangesPasswordDirectlyAndRevokesAllSessions() throws Exception {
        String refresh=login("member",PASSWORD).path("refreshToken").asText();
        JsonNode changed=response(post("/api/account/password-change"),employee,
                Map.of("currentPassword",PASSWORD,"newPassword","New!MemberPass123"),200);
        assertThat(changed.path("message").asText()).isEqualTo("密码修改成功");
        assertThat(changed.path("data").path("status").asText()).isEqualTo("CHANGED");
        response(get("/api/auth/me"),employee,null,401);
        response(post("/api/auth/refresh"),null,Map.of("refreshToken",refresh),401);
        login("member","New!MemberPass123");
        assertThat(jdbc.queryForObject("SELECT password_hash FROM users WHERE id=?",String.class,employeeId))
                .startsWith("{bcrypt-sha256}$2").doesNotContain("New!MemberPass123");
        assertNoSecretInAudit("New!MemberPass123",PASSWORD,refresh);
    }
    @Test void passwordChangeRequiresOriginalPasswordAndStrongDifferentPassword() throws Exception {
        response(post("/api/account/password-change"),employee,
                Map.of("currentPassword","wrong-password","newPassword","New!MemberPass123"),401);
        response(post("/api/account/password-change"),employee,
                Map.of("currentPassword",PASSWORD,"newPassword",PASSWORD),400);
        response(post("/api/account/password-change"),employee,
                Map.of("currentPassword",PASSWORD,"newPassword","Password123!"),400);
        response(post("/api/account/password-change"),employee,
                Map.of("currentPassword",PASSWORD,"newPassword","only-lowercase-password"),400);
        assertThat(login("member",PASSWORD).path("accessToken").asText()).isNotBlank();
    }
    @Test void passwordChangeFailuresAreRateLimited() throws Exception {
        for(int i=0;i<5;i++) response(post("/api/account/password-change"),employee,
                Map.of("currentPassword","wrong-"+i,"newPassword","New!MemberPass123"),401);
        response(post("/api/account/password-change"),employee,
                Map.of("currentPassword",PASSWORD,"newPassword","New!MemberPass123"),429);
    }
    @Test void adminReviewOnlyExposesForgottenPasswordRecovery() throws Exception {
        jdbc.update("INSERT INTO password_requests(user_id,kind,auth_version,created_at,expires_at) " +
                "VALUES (?,'CHANGE',0,now(),now()+interval '1 hour')",employeeId);
        assertThat(ok(get("/api/password-requests"),admin,null).path("total").asLong()).isZero();
        response(get("/api/password-requests?kind=CHANGE"),admin,null,400);
        long legacy=jdbc.queryForObject("SELECT id FROM password_requests WHERE kind='CHANGE'",Long.class);
        response(post("/api/password-requests/"+legacy+"/review"),admin,review("APPROVED"),404);
    }
    @Test void anonymousResetResponseIsUniformAndRequestsAreLimited() throws Exception {
        JsonNode expected=response(post("/api/auth/password-reset-requests"),null,Map.of("username","missing-account"),200);
        for(int i=0;i<9;i++) assertThat(response(post("/api/auth/password-reset-requests"),null,Map.of("username","member"),200)).isEqualTo(expected);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM password_requests",Long.class)).isEqualTo(1);
        assertThat(jdbc.queryForObject("SELECT max(attempts) FROM password_request_limits",Integer.class)).isGreaterThan(5);
        assertThat(jdbc.queryForList("SELECT bucket_key FROM password_request_limits",String.class)).allMatch(v->v.matches("[a-f0-9]{64}"));
        assertThat(login("member",PASSWORD).path("accessToken").asText()).isNotBlank();
    }
    @Test void recoveryTokenIsHashedSingleUseAndDoesNotAppearInListsOrAudit() throws Exception {
        long id=resetRequest();
        JsonNode approval=ok(post("/api/password-requests/"+id+"/review"),admin,review("APPROVED"));
        String token=approval.path("recoveryToken").asText();assertThat(token).hasSize(43);
        assertThat(jdbc.queryForObject("SELECT token_hash FROM password_requests WHERE id=?",String.class,id)).isEqualTo(TokenHashService.sha256(token));
        assertThat(ok(get("/api/password-requests"),admin,null).toString()).doesNotContain(token);
        ok(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","recovered-pass"));
        response(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","recovered-pass"),400);
        response(get("/api/auth/me"),employee,null,401);login("member","recovered-pass");
        assertNoSecretInAudit(token,"recovered-pass");
    }
    @Test void oldRecoveryApprovalDiesWhenAdministratorResetsPassword() throws Exception {
        long id=resetRequest();String token=ok(post("/api/password-requests/"+id+"/review"),admin,review("APPROVED")).path("recoveryToken").asText();
        ok(put("/api/users/"+employeeId+"/password"),admin,Map.of("password","Admin!Replacement123"));
        response(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","not-authorized"),400);
        login("member","Admin!Replacement123");
    }
    @Test void simultaneousApprovalsAndRecoveriesHaveOnlyOneWinner() throws Exception {
        long id=resetRequest();
        var pool=Executors.newFixedThreadPool(2);
        try {
            var approvals=pool.invokeAll(List.<Callable<JsonNode>>of(
                    ()->response(post("/api/password-requests/"+id+"/review"),admin,review("APPROVED"),0),
                    ()->response(post("/api/password-requests/"+id+"/review"),admin,review("APPROVED"),0)));
            List<JsonNode> values=List.of(approvals.get(0).get(),approvals.get(1).get());
            assertThat(values.stream().filter(n->n.path("code").asInt()==0).count()).isEqualTo(1);
            String token=values.stream().filter(n->n.path("code").asInt()==0).findFirst().orElseThrow().path("data").path("recoveryToken").asText();
            var completions=pool.invokeAll(List.<Callable<JsonNode>>of(
                    ()->response(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","concurrent-pass"),0),
                    ()->response(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","concurrent-pass"),0)));
            assertThat(List.of(completions.get(0).get(),completions.get(1).get()).stream().filter(n->n.path("code").asInt()==0).count()).isEqualTo(1);
        } finally {pool.shutdownNow();}
    }

    @Test void failedRecoveryAttemptsRemainLimitedAfterBusinessRollback() throws Exception {
        for(int i=0;i<5;i++) response(post("/api/auth/password-reset"),null,Map.of("token","unknown-token","newPassword","valid-new-pass"),400);
        response(post("/api/auth/password-reset"),null,Map.of("token","unknown-token","newPassword","valid-new-pass"),429);
        assertThat(jdbc.queryForObject("SELECT max(attempts) FROM password_request_limits",Integer.class)).isEqualTo(6);
    }

    @Test void recoveryCredentialExpiresAndDisabledAccountsReceiveUniformAcknowledgment() throws Exception {
        long id=resetRequest();
        String token=ok(post("/api/password-requests/"+id+"/review"),admin,review("APPROVED")).path("recoveryToken").asText();
        at(today.atTime(22,15));
        response(post("/api/auth/password-reset"),null,Map.of("token",token,"newPassword","not-usable-pass"),400);
        jdbc.update("UPDATE users SET status='DISABLED' WHERE id=?",otherId);
        JsonNode disabled=response(post("/api/auth/password-reset-requests"),null,Map.of("username","other"),200);
        JsonNode missing=response(post("/api/auth/password-reset-requests"),null,Map.of("username","does-not-exist"),200);
        assertThat(disabled).isEqualTo(missing);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM password_requests WHERE user_id=?",Long.class,otherId)).isZero();
    }

    @Test void crossDayTasksKeepMinutesAndCommentsCannotReplyAcrossLogs() throws Exception {
        ok(post("/api/tasks"),leader,task("2026-10-29T23:45:00","2026-10-30T00:15:00",employeeId));
        JsonNode days=ok(get("/api/calendar?from=2026-10-29&to=2026-10-30"),employee,null).path("days");
        assertThat(days.get(0).path("taskCount").asInt()).isEqualTo(1);
        assertThat(days.get(1).path("taskCount").asInt()).isEqualTo(1);
        long first=ok(post("/api/logs"),employee,Map.of("content","今天日志")).path("id").asLong();
        long old=jdbc.queryForObject("INSERT INTO work_logs(author_id,log_date,content) VALUES (?,?,'昨天日志') RETURNING id",Long.class,employeeId,today.minusDays(1));
        long comment=ok(post("/api/logs/"+old+"/comments"),leader,Map.of("content","昨日点评")).path("id").asLong();
        response(post("/api/logs/"+first+"/comments"),employee,Map.of("content","不能跨日志回复","parentId",comment),400);
    }

    @Test void subordinateOverviewAndDispatchRequestRestoreCompanyModule() throws Exception {
        // 派发给下级不需要审核，直接生成任务
        JsonNode direct=ok(post("/api/tasks/dispatch-requests"),leader,Map.of(
                "name","派发申请任务","details","完整说明","startDate","2026-10-29T09:30:00",
                "deadline","2026-10-29T17:45:00","urgency","NOT_URGENT","taskType","GENERAL",
                "assigneeIds",List.of(employeeId)));
        assertThat(direct.path("status").asText()).isEqualTo("APPROVED");
        assertThat(direct.path("requestId").isNull()).isTrue();
        long taskId=direct.path("taskId").asLong();
        assertThat(taskId).isPositive();
        assertThat(ok(get("/api/tasks/dispatch-requests/mine"),leader,null).path("items").size()).isZero();

        // 派发给上级必须审核，由接收人的上级（部门负责人）审批
        JsonNode request=ok(post("/api/tasks/dispatch-requests"),leader,Map.of(
                "name","向上派发任务","details","需要上级确认","startDate","2026-10-29T09:30:00",
                "deadline","2026-10-29T17:45:00","urgency","NOT_URGENT","taskType","GENERAL",
                "assigneeIds",List.of(managerId)));
        assertThat(request.path("status").asText()).isEqualTo("PENDING");
        assertThat(request.path("taskId").isNull()).isTrue();
        long requestId=request.path("requestId").asLong();
        assertThat(ok(get("/api/tasks/dispatch-requests/mine"),leader,null)
                .path("items").get(0).path("status").asText()).isEqualTo("PENDING");
        assertThat(ok(get("/api/tasks/dispatch-requests/reviewable"),manager,null)
                .path("items").get(0).path("requestId").asLong()).isEqualTo(requestId);
        assertThat(ok(get("/api/tasks/dispatch-requests/inbox"),manager,null)
                .path("items").get(0).path("requestId").asLong()).isEqualTo(requestId);

        JsonNode approved=ok(post("/api/tasks/dispatch-requests/"+requestId+"/review"),manager,
                Map.of("result","APPROVED","comment","同意派发"));
        assertThat(approved.path("status").asText()).isEqualTo("APPROVED");
        assertThat(approved.path("taskId").asLong()).isPositive();
        assertThat(ok(get("/api/tasks/dispatch-requests/mine"),leader,null)
                .path("items").get(0).path("status").asText()).isEqualTo("APPROVED");
        assertThat(ok(get("/api/audits").param("objectType","TASK").param("action","提交派发申请"),admin,null)
                .path("total").asInt()).isEqualTo(2);
        assertThat(ok(get("/api/audits").param("objectType","TASK").param("action","通过派发申请"),admin,null)
                .path("total").asInt()).isEqualTo(1);

        JsonNode recipients=ok(get("/api/tasks/recipients/all"),leader,null);
        assertThat(recipients.path("items").size()).isEqualTo(4);
        assertThat(recipients.path("items").get(0).path("id").asLong()).isEqualTo(leaderId);
        assertThat(recipients.path("items").get(1).path("id").asLong()).isEqualTo(managerId);
        assertThat(recipients.path("items").get(1).path("realName").asText()).isEqualTo("manager");
        assertThat(recipients.path("items").get(2).path("id").asLong()).isEqualTo(employeeId);
        assertThat(recipients.path("items").get(3).path("id").asLong()).isEqualTo(otherId);

        JsonNode overview=ok(get("/api/tasks/subordinates/overview"),leader,null);
        assertThat(overview.path("total").asInt()).isEqualTo(1);
        JsonNode summary=overview.path("items").get(0);
        assertThat(summary.path("userId").asLong()).isEqualTo(employeeId);
        assertThat(summary.path("departmentId").asLong()).isEqualTo(departmentId);
        assertThat(summary.path("departmentName").asText()).isEqualTo("研发部");
        assertThat(summary.path("teamName").asText()).isEqualTo("移动组");
        assertThat(summary.path("total").asInt()).isEqualTo(1);
        JsonNode assignment=summary.path("tasks").get(0);
        assertThat(assignment.path("taskId").asLong()).isEqualTo(taskId);
        assertThat(assignment.path("assignmentId").asLong()).isPositive();
        assertThat(assignment.path("executionStatus").asText()).isEqualTo("NOT_STARTED");
        assertThat(assignment.path("sender").path("id").asLong()).isEqualTo(leaderId);
        assertThat(assignment.path("assignee").path("realName").asText()).isEqualTo("member");

        assertThat(ok(get("/api/tasks/subordinates/overview"),employee,null).path("total").asInt()).isZero();
        response(get("/api/tasks/recipients/all"),employee,null,403);
        assertThat(ok(get("/api/tasks/received"),employee,null).path("items").size()).isEqualTo(1);
    }

    @Test void disabledApplicantsPendingDispatchIsHiddenFromReviewers() throws Exception {
        JsonNode request=ok(post("/api/tasks/dispatch-requests"),leader,Map.of(
                "name","离职前的派发申请","details","待上级审核","startDate","2026-10-29T09:30:00",
                "deadline","2026-10-29T17:45:00","urgency","NOT_URGENT","taskType","GENERAL",
                "assigneeIds",List.of(managerId)));
        long requestId=request.path("requestId").asLong();
        jdbc.update("UPDATE users SET status='DISABLED' WHERE id=?",leaderId);

        assertThat(ok(get("/api/tasks/dispatch-requests/reviewable"),manager,null)
                .path("total").asInt()).isZero();
        assertThat(ok(get("/api/tasks/dispatch-requests/inbox"),manager,null)
                .path("items").size()).isZero();
        response(post("/api/tasks/dispatch-requests/"+requestId+"/review"),manager,
                Map.of("result","APPROVED"),403);
        assertThat(jdbc.queryForObject("SELECT status FROM task_dispatch_requests WHERE id=?",
                String.class,requestId)).isEqualTo("PENDING");
        assertThat(jdbc.queryForObject("SELECT count(*) FROM tasks WHERE sender_id=?",
                Long.class,leaderId)).isZero();

        jdbc.update("UPDATE users SET status='ACTIVE' WHERE id=?",leaderId);
        assertThat(ok(get("/api/tasks/dispatch-requests/reviewable"),manager,null)
                .path("items").get(0).path("requestId").asLong()).isEqualTo(requestId);
    }

    @Test void departmentManagerCanDispatchToSelfWhenSelectedInMobilePicker() throws Exception {
        JsonNode candidates=ok(get("/api/tasks/recipients/all"),manager,null).path("items");
        assertThat(candidates.findValuesAsText("id")).contains(String.valueOf(managerId));
        JsonNode result=ok(post("/api/tasks/dispatch-requests"),manager,Map.of(
                "name","部门工作","details","本人参与执行","startDate","2026-10-29T09:30:00",
                "deadline","2026-10-29T17:45:00","urgency","NOT_URGENT","taskType","GENERAL",
                "assigneeIds",List.of(managerId)));
        assertThat(result.path("status").asText()).isEqualTo("APPROVED");
        assertThat(ok(get("/api/tasks/received"),manager,null).path("items")
                .findValuesAsText("taskId")).contains(result.path("taskId").asText());
    }

    @Test void progressHistoryAndChangeRequestApprovalWorkOnCloudDatabase() throws Exception {
        long taskId=ok(post("/api/tasks"),leader,task("2026-10-29T09:30:00","2026-10-29T17:45:00",employeeId)).path("taskId").asLong();
        long assignmentId=ok(get("/api/tasks/received"),employee,null).path("items").get(0).path("assignmentId").asLong();

        JsonNode progress=ok(post("/api/tasks/assignments/"+assignmentId+"/progress-updates"),employee,
                Map.of("status","IN_PROGRESS","progressPercent",40,"note","已开始处理"));
        assertThat(progress.path("progressPercent").asInt()).isEqualTo(40);
        assertThat(progress.path("authorName").asText()).isEqualTo("member");
        assertThat(progress.path("createdAt").asText()).isNotBlank();

        response(post("/api/tasks/assignments/"+assignmentId+"/progress-updates"),employee,
                Map.of("status","IN_PROGRESS","progressPercent",20,"note","不允许倒退"),409);
        response(post("/api/tasks/assignments/"+assignmentId+"/progress-updates"),employee,
                Map.of("status","BLOCKED","progressPercent",50),400);

        JsonNode history=ok(get("/api/tasks/assignments/"+assignmentId+"/progress-updates"),employee,null);
        assertThat(history.path("items").size()).isEqualTo(1);
        assertThat(history.path("items").get(0).path("note").asText()).isEqualTo("已开始处理");
        assertThat(ok(get("/api/tasks/subordinates/"+employeeId+"/assignments/"+assignmentId+"/progress-updates"),leader,null)
                .path("items").size()).isEqualTo(1);
        response(get("/api/tasks/subordinates/"+employeeId+"/assignments/"+assignmentId+"/progress-updates"),other,null,403);
        assertThat(ok(get("/api/tasks/received"),employee,null).path("items").get(0).path("progressPercent").asInt())
                .isEqualTo(40);

        JsonNode change=ok(post("/api/tasks/"+taskId+"/change-requests"),leader,Map.of(
                "action","UPDATE","name","改名后的任务","details","更新后的完整说明",
                "startDate","2026-10-29T10:00:00","deadline","2026-10-29T18:00:00",
                "urgency","URGENT","taskType","DEVELOPMENT","assigneeIds",List.of(employeeId)));
        assertThat(change.path("status").asText()).isEqualTo("PENDING");
        assertThat(ok(get("/api/tasks/dispatched"),leader,null).path("items").get(0).path("changePending").asBoolean())
                .isTrue();
        assertThat(ok(get("/api/tasks/change-requests/reviewable"),manager,null)
                .path("items").get(0).path("id").asLong()).isEqualTo(change.path("id").asLong());

        JsonNode approved=ok(post("/api/tasks/change-requests/"+change.path("id").asLong()+"/approve"),manager,
                Map.of("comment","同意修改"));
        assertThat(approved.path("status").asText()).isEqualTo("APPROVED");
        JsonNode detail=ok(get("/api/tasks/"+taskId),leader,null);
        assertThat(detail.path("name").asText()).isEqualTo("改名后的任务");
        assertThat(detail.path("taskType").asText()).isEqualTo("DEVELOPMENT");
        assertThat(detail.path("assignments").get(0).path("progressPercent").asInt()).isEqualTo(40);
    }

    @Test void deleteChangeRequestRequiresApprovalAndDailyItemsSyncPerUser() throws Exception {
        long taskId=ok(post("/api/tasks"),leader,task("2026-10-29T09:30:00","2026-10-29T17:45:00",employeeId)).path("taskId").asLong();
        JsonNode change=ok(post("/api/tasks/"+taskId+"/change-requests"),leader,Map.of("action","DELETE"));
        assertThat(change.path("status").asText()).isEqualTo("PENDING");
        assertThat(ok(get("/api/tasks/"+taskId),leader,null).path("name").asText()).isEqualTo("分钟任务");

        JsonNode rejected=ok(post("/api/tasks/change-requests/"+change.path("id").asLong()+"/reject"),manager,
                Map.of("comment","暂不删除"));
        assertThat(rejected.path("status").asText()).isEqualTo("REJECTED");
        assertThat(ok(get("/api/tasks/"+taskId),leader,null).path("name").asText()).isEqualTo("分钟任务");

        JsonNode second=ok(post("/api/tasks/"+taskId+"/change-requests"),leader,Map.of("action","DELETE"));
        ok(post("/api/tasks/change-requests/"+second.path("id").asLong()+"/approve"),manager,Map.of());
        response(get("/api/tasks/"+taskId),leader,null,404);

        JsonNode daily=ok(post("/api/daily-items"),employee,Map.of(
                "date",today.toString(),"title","整理移动端验收截图","note","下班前完成",
                "colorValue",4292408293L,"startTime","09:30","endTime","10:45","sortOrder",2));
        assertThat(daily.path("completed").asBoolean()).isFalse();
        assertThat(daily.path("colorValue").asLong()).isEqualTo(4292408293L);
        assertThat(daily.path("startTime").asText()).isEqualTo("09:30");
        assertThat(daily.path("endTime").asText()).isEqualTo("10:45");
        assertThat(daily.path("sortOrder").asInt()).isEqualTo(2);
        assertThat(ok(get("/api/daily-items"),employee,null).path("items").get(0).path("title").asText())
                .isEqualTo("整理移动端验收截图");
        assertThat(ok(get("/api/daily-items"),leader,null).path("items").size()).isZero();
        JsonNode updated=ok(put("/api/daily-items/"+daily.path("id").asLong()),employee,
                Map.of("completed",true,"startTime","","endTime","","sortOrder",0));
        assertThat(updated.path("completed").asBoolean()).isTrue();
        assertThat(updated.path("startTime").isNull()).isTrue();
        assertThat(updated.path("endTime").isNull()).isTrue();
        assertThat(updated.path("sortOrder").asInt()).isZero();
        ok(delete("/api/daily-items/"+daily.path("id").asLong()),employee,null);
        assertThat(ok(get("/api/daily-items"),employee,null).path("items").size()).isZero();
    }

    @Test void founderChangeRequestKeepsPendingStatusForMobileClient() throws Exception {
        long founderId=jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code) VALUES ('boss',?,'创始人','FOUNDER') RETURNING id",
                Long.class,passwords.encode(PASSWORD));
        jdbc.update("UPDATE companies SET founder_id=? WHERE id=(SELECT company_id FROM departments WHERE id=?)",founderId,departmentId);
        String founder=login("boss",PASSWORD).path("accessToken").asText();
        long taskId=ok(post("/api/tasks"),founder,task("2026-10-30T09:30:00","2026-10-30T10:30:00",employeeId)).path("taskId").asLong();
        JsonNode change=ok(post("/api/tasks/"+taskId+"/change-requests"),founder,Map.of(
                "action","UPDATE","name","创始人改名","details","完整说明",
                "startDate","2026-10-30T09:30:00","deadline","2026-10-30T11:30:00",
                "urgency","NOT_URGENT","taskType","GENERAL","assigneeIds",List.of(employeeId)));
        // 移动端只接受 PENDING，创始人自动生效后对外仍返回待审视图，实际结果由任务与审计体现
        assertThat(change.path("status").asText()).isEqualTo("PENDING");
        assertThat(jdbc.queryForObject("SELECT name FROM tasks WHERE id=?",String.class,taskId)).isEqualTo("创始人改名");
        assertThat(jdbc.queryForObject("SELECT status FROM task_change_requests WHERE id=?",String.class,change.path("id").asLong()))
                .isEqualTo("APPROVED");
        assertThat(ok(get("/api/audits").param("objectType","TASK").param("action","修改任务"),admin,null)
                .path("total").asInt()).isEqualTo(1);

        long successor=user("handover_target","EMPLOYEE",departmentId,teamId);
        String successorToken=login("handover_target",PASSWORD).path("accessToken").asText();
        long batch=ok(post("/api/users/"+employeeId+"/handover"),admin,
                Map.of("recipientId",successor)).path("id").asLong();
        ok(post("/api/employee-handovers/"+batch+"/confirm"),successorToken,Map.of());
        ok(patch("/api/users/"+employeeId+"/status"),admin,Map.of("status",0));
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM task_handovers h JOIN task_assignments a "
                + "ON a.id=h.original_assignment_id WHERE a.task_id=?",Long.class,taskId)).isEqualTo(1L);
        response(post("/api/tasks/"+taskId+"/change-requests"),founder,Map.of("action","DELETE"),409);
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM task_handovers",Long.class)).isEqualTo(1L);
    }

    @Test void crmScopesTransactionalBenefitsActivitiesAndRevenueMatchMobileContract() throws Exception {
        long founderId=jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code) " +
                "VALUES ('crm_boss',?,'CRM负责人','FOUNDER') RETURNING id",Long.class,passwords.encode(PASSWORD));
        jdbc.update("UPDATE companies SET founder_id=? WHERE id=(SELECT company_id FROM departments WHERE id=?)",
                founderId,departmentId);
        String founder=login("crm_boss",PASSWORD).path("accessToken").asText();

        JsonNode customer=ok(post("/api/crm/customers"),crmFounder(),Map.of("ownerIds",List.of(managerId,adminId),
                "name","星河会员","category","PERSON","business","PERFORMANCE",
                "memberTier","演出年卡","remark","仅保存业务备注"));
        long customerId=customer.path("id").asLong();
        assertThat(customer.path("departmentId").asLong()).isEqualTo(departmentId);
        assertThat(ok(get("/api/crm/customers"),manager,null).path("total").asInt()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers?keyword=演出年卡"),manager,null).path("total").asInt()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers?business=演出活动"),manager,null).path("total").asInt()).isEqualTo(1);
        assertThat(ok(get("/api/crm/customers"),employee,null).path("total").asInt()).isZero();
        assertThat(ok(get("/api/crm/customers"),other,null).path("total").asInt()).isZero();

        long benefit=jdbc.queryForObject("INSERT INTO crm_benefits(customer_id,title,total_count,annual_card) " +
                "VALUES (?,'年卡观演次数',2,true) RETURNING id",Long.class,customerId);
        response(post("/api/crm/benefits/"+benefit+"/redeem"),employee,Map.of(),403);
        assertThat(ok(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,Map.of())
                .path("used").asInt()).isEqualTo(1);
        assertThat(ok(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,Map.of())
                .path("serviceStatus").asText()).isEqualTo("COMPLETED");
        response(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,Map.of(),409);

        JsonNode activity=ok(post("/api/crm/activities"),manager,Map.of(
                "customerId",customerId,"kind","PERFORMANCE","title","会员专场",
                "date",today.toString(),"status","COMPLETED",
                "participantIds",List.of(employeeId,employeeId),"revenueAmountFen",128800L));
        assertThat(activity.path("participantIds").size()).isEqualTo(1);
        assertThat(ok(get("/api/hr/employees/"+employeeId+"/activities"),manager,null).size()).isEqualTo(1);
        response(get("/api/crm/revenue/summary?month="+YearMonth.from(today)),manager,null,403);
        JsonNode revenue=ok(get("/api/crm/revenue/summary?month="+YearMonth.from(today)),founder,null);
        assertThat(revenue.path("totalAmountFen").asLong()).isEqualTo(128800L);
        assertThat(revenue.path("byBusinessFen").path("PERFORMANCE").asLong()).isEqualTo(128800L);
    }

    @Test void hrProfilesAreBoundToExistingAccountsAndContractFieldsArePermissionScoped() throws Exception {
        long founderId=jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code) " +
                "VALUES ('hr_boss',?,'HR负责人','FOUNDER') RETURNING id",Long.class,passwords.encode(PASSWORD));
        jdbc.update("UPDATE companies SET founder_id=? WHERE id=(SELECT company_id FROM departments WHERE id=?)",
                founderId,departmentId);
        String founder=login("hr_boss",PASSWORD).path("accessToken").asText();
        LocalDate contractEnd=today.plusDays(7);

        response(post("/api/hr/employees"),manager,Map.of(
                "userId",employeeId,"duty","客户服务","contractEnd",contractEnd.toString()),403);
        JsonNode archive=ok(post("/api/hr/employees"),founder,Map.of(
                "userId",employeeId,"duty","客户服务","contractEnd",contractEnd.toString(),
                "contractArchiveStatus","ARCHIVED"));
        assertThat(archive.path("id").asLong()).isEqualTo(employeeId);
        assertThat(archive.path("contractArchiveStatus").asText()).isEqualTo("MISSING");

        JsonNode managerView=ok(get("/api/hr/employees?contractExpiringDays=30"),manager,null);
        assertThat(managerView.path("items").size()).isEqualTo(1);
        assertThat(managerView.path("items").get(0).path("contractEnd").asText())
                .isEqualTo(contractEnd.toString());
        assertThat(managerView.path("items").get(0).path("contractArchiveStatus").asText())
                .isEqualTo("RESTRICTED");
        assertThat(ok(get("/api/hr/employees?keyword=研发部"),manager,null).path("total").asInt()).isEqualTo(3);
        response(get("/api/hr/employees"),employee,null,403);
    }

    @Test void administratorStartsOneRecipientHandoverBeforeDisablingEmployee() throws Exception {
        long successor=user("successor","EMPLOYEE",departmentId,teamId);
        String successorToken=login("successor",PASSWORD).path("accessToken").asText();
        long taskId=ok(post("/api/tasks"),leader,
                task(today.plusDays(1)+"T09:00:00",today.plusDays(2)+"T18:00:00",employeeId))
                .path("taskId").asLong();
        long assignment=ok(get("/api/tasks/received"),employee,null).path("items").get(0)
                .path("assignmentId").asLong();
        ok(post("/api/tasks/assignments/"+assignment+"/progress-updates"),employee,
                Map.of("status","IN_PROGRESS","progressPercent",45,"note","已完成资料核对"));
        long personal=jdbc.queryForObject("INSERT INTO personal_tasks(owner_id,name,details) " +
                "VALUES (?,'待办','交接说明') RETURNING id",Long.class,employeeId);
        long daily=jdbc.queryForObject("INSERT INTO daily_items(user_id,item_date,title) " +
                "VALUES (?,?,'每日事项') RETURNING id",Long.class,employeeId,today);
        long customer=jdbc.queryForObject("INSERT INTO crm_customers(name,category,business,owner_id) " +
                "VALUES ('交接客户','COMPANY','业务',?) RETURNING id",Long.class,employeeId);
        long activity=jdbc.queryForObject("INSERT INTO crm_activities(customer_id,kind,title,status," +
                "activity_date,owner_id) VALUES (?,'VISIT','待跟进','PENDING',?,?) RETURNING id",
                Long.class,customer,today,employeeId);

        response(patch("/api/users/"+employeeId+"/status"),admin,Map.of("status",0),409);
        JsonNode started=ok(post("/api/users/"+employeeId+"/handover"),admin,
                Map.of("recipientId",successor));
        String handoverId=started.path("id").asText();
        response(post("/api/users/"+employeeId+"/handover"),admin,
                Map.of("recipientId",successor),409);
        response(post("/api/employee-handovers/"+handoverId+"/confirm"),leader,Map.of(),403);
        JsonNode completed=ok(post("/api/employee-handovers/"+handoverId+"/confirm"),successorToken,Map.of());
        assertThat(completed.path("status").asText()).isEqualTo("COMPLETED");
        response(post("/api/employee-handovers/"+handoverId+"/confirm"),successorToken,Map.of(),409);
        ok(patch("/api/users/"+employeeId+"/status"),admin,Map.of("status",0));
        JsonNode received=ok(get("/api/tasks/received"),successorToken,null).path("items").get(0);
        assertThat(received.path("taskId").asLong()).isEqualTo(taskId);
        assertThat(received.path("executionStatus").asText()).isEqualTo("IN_PROGRESS");
        assertThat(received.path("progressPercent").asInt()).isEqualTo(45);
        assertThat(received.path("handoverFromName").asText()).isEqualTo("member");
        assertThat(jdbc.queryForObject("SELECT owner_id FROM personal_tasks WHERE id=?",Long.class,personal))
                .isEqualTo(successor);
        assertThat(jdbc.queryForObject("SELECT user_id FROM daily_items WHERE id=?",Long.class,daily))
                .isEqualTo(successor);
        assertThat(jdbc.queryForObject("SELECT owner_id FROM crm_customers WHERE id=?",Long.class,customer))
                .isEqualTo(employeeId);
        assertThat(jdbc.queryForObject("SELECT owner_id FROM crm_activities WHERE id=?",Long.class,activity))
                .isEqualTo(successor);
        JsonNode items=ok(get("/api/employee-handovers/"+handoverId+"/items"),successorToken,null);
        assertThat(items.findValuesAsText("itemType")).contains("TASK","PERSONAL_TASK",
                "DAILY_ITEM","CRM_ACTIVITY");
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM task_handovers WHERE original_assignment_id=?",
                Long.class,assignment)).isEqualTo(1L);
        JsonNode deleteRequest=ok(post("/api/tasks/"+taskId+"/change-requests"),leader,Map.of("action","DELETE"));
        response(post("/api/tasks/change-requests/"+deleteRequest.path("id").asLong()+"/approve"),manager,Map.of(),409);
        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM task_handovers WHERE original_assignment_id=?",
                Long.class,assignment)).isEqualTo(1L);
    }

    @Test void crmDetailsAndContractFilesUseRealRecordsAndServerPermissions() throws Exception {
        jdbc.update("INSERT INTO crm_mall_members(member_id) VALUES ('mall-1')");
        jdbc.update("INSERT INTO crm_mall_orders(member_id,order_number,product_summary,amount_fen,ordered_at,status) " +
                "VALUES ('mall-1','order-1','商品',1288,now(),'PAID')");
        jdbc.update("INSERT INTO crm_ticket_passes(card_id,tier,valid_from,valid_until,total_count) " +
                "VALUES ('card-1','金卡',?, ?,2)", today.minusDays(1), today.plusDays(30));
        JsonNode customer=ok(post("/api/crm/customers"),crmFounder(),Map.of("ownerIds",List.of(managerId,adminId),
                "name","客户","category","PERSON","business","PERFORMANCE"));
        long customerId=customer.path("id").asLong();
        response(put("/api/crm/customers/"+customerId),manager,Map.of(
                "name","客户","category","PERSON","business","PERFORMANCE",
                "linkedMallMemberId","fake"),403);
        jdbc.update("UPDATE crm_mall_members SET verified_customer_id=? WHERE member_id='mall-1'", customerId);
        jdbc.update("UPDATE crm_ticket_passes SET verified_customer_id=? WHERE card_id='card-1'", customerId);
        assertThat(ok(get("/api/crm/customers/"+customerId+"/candidates?type=MALL"),manager,null)
                .path("items").get(0).path("id").asText()).isEqualTo("mall-1");
        ok(post("/api/crm/customers/"+customerId+"/links").header("X-Client-Source","WEB"),admin,
                Map.of("type","MALL","sourceId","mall-1"));
        JsonNode updated=ok(post("/api/crm/customers/"+customerId+"/links").header("X-Client-Source","WEB"),admin,
                Map.of("type","TICKET","sourceId","card-1"));
        assertThat(updated.path("linkedTicketCardId").asText()).isEqualTo("card-1");
        JsonNode mall=ok(get("/api/crm/customers/"+customerId+"/mall-orders"),manager,null)
                .path("items").get(0);
        assertThat(mall.path("amountFen").asLong()).isEqualTo(1288);
        assertThat(mall.path("orderNo").asText()).isEqualTo("order-1");
        assertThat(mall.path("customerId").asLong()).isEqualTo(customerId);
        long benefit=jdbc.queryForObject("INSERT INTO crm_benefits(customer_id,title,total_count,annual_card) " +
                "VALUES (?,'年卡权益',2,true) RETURNING id",Long.class,customerId);
        ok(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,
                Map.of("note","到场","activityTitle","冬季演出"));
        JsonNode pass=ok(get("/api/crm/customers/"+customerId+"/ticket-pass"),manager,null);
        assertThat(pass.path("remainingCount").asInt()).isEqualTo(1);
        assertThat(pass.path("cardNo").asText()).isEqualTo("card-1");
        assertThat(pass.path("usages").get(0).path("eventName").asText()).isEqualTo("冬季演出");
        JsonNode redemption=ok(get("/api/crm/customers/"+customerId+"/benefit-redemptions"),manager,null)
                .path("items").get(0);
        assertThat(redemption.path("note").asText()).isEqualTo("到场");
        assertThat(redemption.path("benefitTitle").asText()).isEqualTo("年卡权益");
        assertThat(redemption.path("activityTitle").asText()).isEqualTo("冬季演出");
        response(get("/api/crm/customers/"+customerId+"/mall-orders"),other,null,404);

        MockMultipartFile file=new MockMultipartFile("file","contract.pdf","application/pdf",
                "%PDF-1.4\ncontract".getBytes(StandardCharsets.UTF_8));
        var upload=multipart("/api/hr/employees/"+employeeId+"/contracts").file(file)
                .header("Authorization","Bearer "+manager);
        assertThat(mvc.perform(upload).andReturn().getResponse().getStatus()).isEqualTo(403);
        long founderId=jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code) " +
                "VALUES ('contract_founder',?,'负责人','FOUNDER') RETURNING id",Long.class,passwords.encode(PASSWORD));
        String founder=login("contract_founder",PASSWORD).path("accessToken").asText();
        var good=multipart("/api/hr/employees/"+employeeId+"/contracts").file(file)
                .header("Authorization","Bearer "+founder);
        JsonNode uploaded=json.readTree(mvc.perform(good).andReturn().getResponse().getContentAsString()).path("data");
        assertThat(uploaded.path("archiveStatus").asText()).isEqualTo("PENDING");
        assertThat(uploaded.path("fileType").asText()).isEqualTo("application/pdf");
        assertThat(uploaded.path("employeeId").asLong()).isEqualTo(employeeId);
        assertThat(ok(get("/api/hr/employees/"+employeeId+"/contracts"),founder,null)
                .path("total").asInt()).isEqualTo(1);
        assertThat(ok(get("/api/hr/contracts/pending"),admin,null).path("total").asInt()).isEqualTo(1);
        long fileId=uploaded.path("id").asLong();
        response(post("/api/hr/employees/"+employeeId+"/contracts/"+fileId+"/review"),founder,
                Map.of("version",0,"decision","APPROVE"),403);
        JsonNode archived=ok(post("/api/hr/employees/"+employeeId+"/contracts/"+fileId+"/review"),admin,
                Map.of("version",0,"decision","APPROVE","reason","材料完整"));
        assertThat(archived.path("archiveStatus").asText()).isEqualTo("ARCHIVED");
        assertThat(archived.path("reviewedBy").asLong()).isEqualTo(adminId);
        assertThat(archived.path("version").asLong()).isEqualTo(1);
        assertThat(ok(get("/api/hr/contracts/pending"),admin,null).path("total").asInt()).isZero();
        response(post("/api/hr/employees/"+employeeId+"/contracts/"+fileId+"/review"),admin,
                Map.of("version",0,"decision","REJECT","reason","过期"),409);
        assertThat(ok(get("/api/hr/employees"),founder,null).path("items").toString())
                .contains("ARCHIVED");
        response(get(uploaded.path("url").asText()),manager,null,403);
        assertThat(mvc.perform(get(uploaded.path("url").asText()).header("Authorization","Bearer "+founder))
                .andReturn().getResponse().getContentAsByteArray()).startsWith("%PDF".getBytes(StandardCharsets.UTF_8));
        String signedUrl=uploaded.path("downloadUrl").asText();
        java.net.URI signed=java.net.URI.create(signedUrl);
        assertThat(signed.getScheme()).isIn("http","https");
        String signedPath=signed.getRawPath()+"?"+signed.getRawQuery();
        assertThat(mvc.perform(get(signedPath)).andReturn().getResponse().getContentAsByteArray())
                .startsWith("%PDF".getBytes(StandardCharsets.UTF_8));
        response(get(signedPath.replace("sig=", "sig=x")),null,null,404);
        jdbc.update("UPDATE users SET status='DISABLED' WHERE id=?",founderId);
        response(get(signedPath),null,null,404);
    }

    @Test void mobileCrmWorkflowUsesMergedGatewayPathsAndFields() throws Exception {
        long customerId=ok(post("/api/crm/customers"),crmFounder(),Map.of("ownerIds",List.of(managerId,adminId),
                "name","线下客户","category","PERSON","business","SERVICE")).path("id").asLong();
        String path="/api/crm/customers/"+customerId;
        JsonNode order=ok(post(path+"/offline-orders"),manager,Map.of(
                "referenceNo","paper-1","summary","活动席位","date",today.toString(),
                "amountFen",12345,"note","人工登记"));
        long orderId=order.path("id").asLong();
        assertThat(order.path("status").asText()).isEqualTo("PENDING");
        assertThat(order.path("referenceNo").asText()).isEqualTo("paper-1");
        assertThat(ok(get(path+"/offline-orders?page=1&size=20"),manager,null)
                .path("items").get(0).path("amountFen").asLong()).isEqualTo(12345);
        JsonNode updated=ok(put(path+"/offline-orders/"+orderId),manager,Map.of(
                "referenceNo","paper-2","summary","服务项目","date",today.toString(),
                "amountFen",22345,"note","修订"));
        assertThat(updated.path("id").asLong()).isEqualTo(orderId);
        assertThat(updated.path("version").asInt()).isEqualTo(1);
        response(get(path+"/offline-orders"),other,null,403);
        jdbc.update("UPDATE crm_offline_orders SET status='APPROVED' WHERE id=?",orderId);
        response(put(path+"/offline-orders/"+orderId),manager,Map.of(
                "referenceNo","paper-3","summary","已审核不可改","date",today.toString(),
                "amountFen",1,"note",""),409);

        JsonNode request=ok(post(path+"/service-requests"),manager,Map.of(
                "type","BENEFIT_CONFIG","targetId","","reason","补发两次会员服务"));
        assertThat(request.path("status").asText()).isEqualTo("PENDING");
        assertThat(request.path("type").asText()).isEqualTo("BENEFIT_CONFIG");
        assertThat(request.path("operatorName").asText()).isEqualTo("manager");
        assertThat(ok(get(path+"/service-requests?page=1&size=20"),manager,null)
                .path("items").get(0).path("id").asLong()).isEqualTo(request.path("id").asLong());
        response(post(path+"/service-requests"),manager,Map.of(
                "type","BENEFIT_CONFIG","targetId","","reason","重复申请权益"),409);

        long benefit=jdbc.queryForObject("INSERT INTO crm_benefits(customer_id,title,total_count) " +
                "VALUES (?,'会员服务',2) RETURNING id",Long.class,customerId);
        ok(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,Map.of());
        long redemption=jdbc.queryForObject("SELECT id FROM crm_benefit_redemptions WHERE benefit_id=?",
                Long.class,benefit);
        assertThat(ok(post(path+"/service-requests"),manager,Map.of(
                "type","REDEMPTION_REVERSAL","targetId",String.valueOf(redemption),
                "reason","误核销需要纠正")).path("type").asText()).isEqualTo("REDEMPTION_REVERSAL");
        response(post(path+"/service-requests"),manager,Map.of(
                "type","REDEMPTION_REVERSAL","targetId","99999","reason","错误客户的记录"),400);
    }

    @Test void crmReviewsApplyBusinessChangesOnce() throws Exception {
        jdbc.update("INSERT INTO users(username,password_hash,real_name,role_code) " +
                "VALUES ('crm_reviewer',?,'审批人','FOUNDER')",passwords.encode(PASSWORD));
        String founder=login("crm_reviewer",PASSWORD).path("accessToken").asText();
        long customerId=ok(post("/api/crm/customers"),crmFounder(),Map.of("ownerIds",List.of(managerId,adminId),
                "name","审批客户","category","PERSON","business","PERFORMANCE")).path("id").asLong();
        String path="/api/crm/customers/"+customerId;
        JsonNode order=ok(post(path+"/offline-orders"),manager,Map.of(
                "referenceNo","paper-review","summary","演出服务","date",today.toString(),
                "amountFen",5000,"note","登记"));
        long orderId=order.path("id").asLong();
        assertThat(ok(get("/api/crm/offline-orders?status=PENDING&page=1&size=20"),founder,null)
                .path("items").get(0).path("orderNumber").asText()).isEqualTo("paper-review");
        assertThat(ok(get("/api/crm/offline-orders/"+orderId),founder,null)
                .path("attachments").isArray()).isTrue();
        response(post("/api/crm/offline-orders/"+orderId+"/review"),founder,
                Map.of("version",0),400);
        response(post("/api/crm/offline-orders/"+orderId+"/review"),manager,
                Map.of("version",0,"decision","APPROVE","reason","通过"),403);
        assertThat(ok(post("/api/crm/offline-orders/"+orderId+"/review"),founder,
                Map.of("version",0,"decision","APPROVE","reason","通过")).path("status").asText())
                .isEqualTo("APPROVED");
        response(post("/api/crm/offline-orders/"+orderId+"/review"),founder,
                Map.of("version",0,"decision","APPROVE","reason","重复"),409);

        long benefitRequest=ok(post(path+"/service-requests"),manager,Map.of(
                "type","BENEFIT_CONFIG","targetId","","reason","新配会员服务两次"))
                .path("id").asLong();
        assertThat(ok(get("/api/crm/service-requests?status=PENDING&type=BENEFIT_CONFIG&page=1&size=20"),
                founder,null).path("items").get(0).path("type").asText()).isEqualTo("BENEFIT_CONFIG");
        assertThat(ok(get("/api/crm/service-requests/"+benefitRequest),founder,null)
                .path("targetSummary").asText()).isEqualTo("新增权益配置");
        assertThat(ok(post("/api/crm/service-requests/"+benefitRequest+"/review").header("X-Client-Source","WEB"),admin,
                Map.of("version",0,"decision","APPROVE","reason","核准",
                        "quantity",2,"benefitName","会员服务")).path("status").asText())
                .isEqualTo("APPROVED");
        assertThat(jdbc.queryForObject("SELECT total_count FROM crm_benefits WHERE customer_id=?",
                Integer.class,customerId)).isEqualTo(2);
        long benefit=jdbc.queryForObject("SELECT id FROM crm_benefits WHERE customer_id=?",Long.class,customerId);
        ok(post("/api/crm/benefits/"+benefit+"/redeem").header("X-Client-Source","WEB"),admin,Map.of());
        long redemption=jdbc.queryForObject("SELECT id FROM crm_benefit_redemptions WHERE benefit_id=?",
                Long.class,benefit);
        long reversal=ok(post(path+"/service-requests"),manager,Map.of(
                "type","REDEMPTION_REVERSAL","targetId",String.valueOf(redemption),
                "reason","错误核销请恢复"))
                .path("id").asLong();
        ok(post("/api/crm/service-requests/"+reversal+"/review").header("X-Client-Source","WEB"),admin,
                Map.of("version",0,"decision","APPROVE","reason","确认误核销"));
        assertThat(jdbc.queryForObject("SELECT used_count FROM crm_benefits WHERE id=?",
                Integer.class,benefit)).isZero();
        assertThat(jdbc.queryForObject("SELECT reversed_at IS NOT NULL FROM crm_benefit_redemptions WHERE id=?",
                Boolean.class,redemption)).isTrue();
        response(post("/api/crm/service-requests/"+reversal+"/review").header("X-Client-Source","WEB"),admin,
                Map.of("version",0,"decision","APPROVE","reason","重复"),409);

        jdbc.update("INSERT INTO crm_ticket_passes(card_id,tier,valid_from,valid_until,total_count) " +
                "VALUES ('review-pass','金卡',?,?,2)",today.minusDays(1),today.plusDays(10));
        jdbc.update("UPDATE crm_ticket_passes SET verified_customer_id=? WHERE card_id='review-pass'", customerId);
        ok(post(path+"/links").header("X-Client-Source","WEB"),admin,Map.of("type","TICKET","sourceId","review-pass"));
        long renewal=ok(post(path+"/service-requests"),manager,Map.of(
                "type","TICKET_RENEWAL","targetId","review-pass","reason","年卡申请续期"))
                .path("id").asLong();
        ok(post("/api/crm/service-requests/"+renewal+"/review").header("X-Client-Source","WEB"),admin,Map.of(
                "version",0,"decision","APPROVE","reason","核准续期",
                "validUntil",today.plusDays(50).toString()));
        assertThat(jdbc.queryForObject("SELECT valid_until FROM crm_ticket_passes WHERE card_id='review-pass'",
                LocalDate.class)).isEqualTo(today.plusDays(50));
    }

    @Test void latestGatewayActivityEditAndAuditPathsPersistChanges() throws Exception {
        long customerId=ok(post("/api/crm/customers"),crmFounder(),Map.of("ownerIds",List.of(managerId,adminId),
                "name","跟进客户","category","PERSON","business","SERVICE")).path("id").asLong();
        long activityId=ok(post("/api/crm/activities"),manager,Map.of(
                "customerId",customerId,"kind","SERVICE","title","首次拜访",
                "date",today.toString(),"status","PENDING","participantIds",List.of(employeeId)))
                .path("id").asLong();
        JsonNode updated=ok(put("/api/crm/activities/"+activityId),manager,Map.of(
                "customerId",customerId,"title","续约跟进","date",today.plusDays(1).toString(),
                "status","IN_PROGRESS","participantIds",List.of(employeeId,leaderId),"note","已联系"));
        assertThat(updated.path("title").asText()).isEqualTo("续约跟进");
        assertThat(updated.path("participantIds").size()).isEqualTo(2);
        assertThat(ok(get("/api/crm/customers/"+customerId+"/audit?page=1&size=20"),manager,null)
                .path("items").get(0).path("action").asText()).isEqualTo("ACTIVITY_UPDATED");
        response(get("/api/crm/customers/"+customerId+"/audit"),employee,null,403);
        response(put("/api/crm/activities/"+activityId),other,Map.of(
                "customerId",customerId,"title","越权修改","date",today.toString(),
                "status","COMPLETED","participantIds",List.of(),"note",""),404);
    }

    @Test void reminderWindowAndProfileApprovalRespectCurrentAssignments() throws Exception {
        String founder = crmFounder();
        long id = ok(post("/api/crm/customers"), founder, Map.of("name","授权客户","ownerIds",List.of(employeeId)))
                .path("id").asLong();
        String customer = "/api/crm/customers/" + id;
        response(get(customer), manager, null, 404);
        response(put(customer + "/owner"), manager, Map.of("ownerId",managerId), 403);
        for (int offset : List.of(-10,0,3,4)) {
            ok(post("/api/crm/activities"), founder, Map.of("kind","FOLLOW_UP","customerId",id,
                    "title","回访" + offset,"date",today.toString(),"nextPlan","联系客户",
                    "nextFollowUpDate",today.plusDays(offset).toString()));
        }
        ok(post("/api/crm/activities"), founder, Map.of("kind","FOLLOW_UP","customerId",id,"status","COMPLETED",
                "title","已回访","date",today.toString(),"nextFollowUpDate",today.toString()));
        for (String suffix : List.of("", "?scope=authorized&days=3")) {
            JsonNode items = ok(get("/api/crm/follow-ups/reminders"+suffix),employee,null).path("items");
            assertThat(items.findValuesAsText("title")).containsExactly("回访-10","回访0","回访3");
        }
        assertThat(ok(get("/api/crm/follow-ups/reminders"),manager,null).path("items").size()).isZero();
        assertThat(jdbc.queryForObject("SELECT count(*) FROM daily_items", Long.class)).isZero();
        Map<String,String> change = Map.of("name","新姓名","business","SERVICE","remark","已确认");
        response(put(customer), employee, change, 403);
        response(post(customer+"/change-requests"), manager, change, 404);
        long request = ok(post(customer+"/change-requests"),employee,change).path("id").asLong();
        String review = "/api/crm/change-requests/"+request+"/review";
        assertThat(ok(get(customer),employee,null).path("name").asText()).isEqualTo("授权客户");
        response(post(review), employee, Map.of("decision","APPROVE"),403);
        ok(post(review),founder,Map.of("decision","APPROVE"));
        response(post(review),founder,Map.of("decision","APPROVE"),409);
        assertThat(ok(get(customer),employee,null).path("name").asText()).isEqualTo("新姓名");
        ok(put(customer+"/owner"),founder,Map.of("ownerId",managerId));
        assertThat(ok(get("/api/crm/follow-ups/reminders"),employee,null).path("items").size()).isZero();
    }

    @Test void importsTemplateOrderAndBenefitSnapshotWithScopedReads() throws Exception {
        String founder = crmFounder();
        long id = ok(post("/api/crm/customers"), founder, Map.of("name","会员甲","ownerIds",List.of(adminId,employeeId)))
                .path("id").asLong();
        var file = new MockMultipartFile("file","orders.xlsx","application/octet-stream",
                new org.springframework.core.io.ClassPathResource("crm/order-template-example.xlsx").getInputStream());
        var upload = multipart("/api/crm/mall-imports").file(file).header("X-Client-Source","WEB");
        JsonNode batch = ok(upload, admin, null);
        assertThat(batch.path("ready").asInt()).isOne();
        assertThat(batch.path("unmatched").asInt()).isOne();
        String path = "/api/crm/mall-imports/" + batch.path("id").asLong();
        JsonNode preview = ok(get(path+"/rows").header("X-Client-Source","WEB"),admin,null).path("items").get(0);
        assertThat(preview.path("memberNote").asText()).isEqualTo(" 会员甲 ");
        assertThat(preview.path("matchType").asText()).isEqualTo("MEMBER_NOTE");
        ok(post(path+"/commit").header("X-Client-Source","WEB"),admin,Map.of("version",0));
        String orders = "/api/crm/customers/"+id+"/mall-orders";
        JsonNode row = ok(get(orders),founder,null).path("items").get(0);
        assertThat(row.path("orderNo").asText()).isEqualTo("00001");
        assertThat(row.path("amountFen").asLong()).isEqualTo(12345);
        assertThat(row.path("paidAmountFen").isIntegralNumber()).isTrue();
        assertThat(row.path("paidAmountFen").asLong()).isZero();
        assertThat(row.path("trackingNumber").asText()).isEqualTo("00004");
        assertThat(row.path("activityCount").asInt()).isZero();
        assertThat(row.path("savedAmountFen").asLong()).isEqualTo(1234);
        assertThat(ok(get(orders),employee,null).path("items").get(0).path("recipientPhone").isNull()).isTrue();
        assertThat(ok(get("/api/crm/customers/"+id),employee,null).path("savedAmountFen").asLong()).isEqualTo(1234);
        assertThat(ok(get("/api/crm/mall-orders"),manager,null).path("total").asInt()).isZero();
        response(get(orders),manager,null,404);
    }

    private String crmFounder() throws Exception {
        user("assignment_founder", "FOUNDER", null, null);
        return login("assignment_founder", PASSWORD).path("accessToken").asText();
    }

    private void at(LocalDateTime time) { instant=time.atZone(ZONE).toInstant(); }
    private long user(String name,String role,Long department,Long team) {
        return jdbc.queryForObject("INSERT INTO users(username,password_hash,real_name,role_code,department_id,team_id) VALUES (?,?,?,?,?,?) RETURNING id",
                Long.class,name,passwords.encode(PASSWORD),name,role,department,team);
    }
    private Map<String,Object> task(String start,String end,long user) {return Map.of("name","分钟任务","details","完整说明","startDate",start,"deadline",end,"urgency","NOT_URGENT","assigneeIds",List.of(user));}
    private Map<String,Object> review(String decision) {return Map.of("decision",decision,"identityVerified",true,"currentPassword",PASSWORD);}
    private long resetRequest() throws Exception {
        ok(post("/api/auth/password-reset-requests"),null,Map.of("username","member"));
        return jdbc.queryForObject("SELECT max(id) FROM password_requests WHERE user_id=? AND kind='RESET'",Long.class,employeeId);
    }
    private JsonNode login(String name,String pass) throws Exception {return ok(post("/api/auth/login"),null,Map.of("username",name,"password",pass));}
    private JsonNode ok(MockHttpServletRequestBuilder request,String token,Object body) throws Exception {return response(request,token,body,200).path("data");}
    private JsonNode response(MockHttpServletRequestBuilder request,String token,Object body,int expected) throws Exception {
        if(token!=null) request.header("Authorization","Bearer "+token);
        if(body!=null) request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        var result=mvc.perform(request).andReturn();
        if(expected!=0) assertThat(result.getResponse().getStatus()).as("HTTP 状态").isEqualTo(expected);
        JsonNode value=json.readTree(result.getResponse().getContentAsString(StandardCharsets.UTF_8));
        assertThat(value.has("code") && value.path("code").isIntegralNumber()).isTrue();
        return value;
    }
    private void assertNoSecretInAudit(String... secrets) {
        String audit=jdbc.queryForList("SELECT action,object_type,object_id,detail FROM operation_audits").toString();
        for(String secret:secrets) assertThat(audit).doesNotContain(secret);
    }
}
