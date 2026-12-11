import '../core/daily_todos.dart';
import '../core/models.dart';
import '../core/holiday_calendar.dart';

class AppFailure implements Exception {
  final String message;
  const AppFailure(this.message);
  @override
  String toString() => message;
}

abstract class PandoraRepository {
  Future<UserProfile?> restore();
  Future<UserProfile> login(String username, String password);
  Future<void> logout();
  Future<void> requestPasswordReset(String username);

  /// Authenticated self-service change; server verifies the current password.
  Future<void> changePassword(
      {required String currentPassword, required String newPassword});
  Future<List<WorkLog>> logs({String? date, String? status});
  Future<WorkLog> saveLog(String content, {int? id, String? date});
  Future<WorkLog> submitLog(int id);
  Future<List<LogComment>> comments(int logId);
  Future<LogComment> addComment(int logId, String content, {int? parentId});
  Future<Overview> overview();
  Future<List<TrendPoint>> trend(int days);
  Future<List<String>> unsubmitted();
  Future<List<TaskItem>> tasks({required bool personal});
  Future<TaskItem> createPersonalTask(String name, String details);
  Future<void> updateTask(TaskItem item, String status);

  /// Append a progress update with status, completion percentage, and note.
  Future<void> updateTaskProgress(TaskItem item,
      {required String status, required int percent, required String note});

  /// Chronological, permission-scoped history supplied by backend (not fabricated locally).
  Future<List<TaskProgressRecord>> taskProgressHistory(int assignmentId);

  /// Read-only, backend-authorized subordinate progress history. No ability to
  /// edit another person's task. Used for manager problem follow-up.
  Future<List<TaskProgressRecord>> subordinateTaskProgressHistory(
      int userId, int assignmentId);
  Future<List<CompanyItem>> companyMatters();
  Future<List<CompanyItem>> companyImportantTasks();
  Future<List<CalendarDay>> calendar(String from, String to);

  /// China mainland holiday calendar; no user tasks or personal todos included.
  Future<HolidayYearData> holidayYear(int year);
  Future<List<TaskItem>> taskMap();

  /// 服务端汇总当前用户授权数据并调用 DeepSeek；refresh=true 跳过 5 分钟缓存。
  Future<AiAnalysis> aiMapAnalysis({bool refresh = false});
  Future<List<UserProfile>> recipients();

  /// Company-wide candidate list for dispatch approval requests.
  Future<List<UserProfile>> companyMembers();

  /// Server checks permission and creates a PENDING approval request, not a live task.
  Future<String> submitDispatchRequest(
      {required String name,
      required String details,
      required String startDate,
      required String deadline,
      required String urgency,
      required String taskType,
      required List<int> assigneeIds});

  /// Requests waiting for this user's direct-manager review.
  Future<List<DispatchReview>> dispatchReviewInbox();
  Future<void> reviewDispatchRequest(int requestId, {required bool approve});

  /// All authorized subordinates' tasks, regardless of sender.

  /// Only authorized managers receive handovers. Disabled employees' unfinished
  /// assignments are queued by the server; clients do not infer pending state.
  Future<List<TaskHandover>> taskHandovers();

  /// Permission-scoped eligible *active* successors for one handover.
  Future<List<UserProfile>> handoverCandidates(String handoverId);

  /// Server atomically reassigns the assignment and stores an audit record.
  Future<TaskHandover> confirmTaskHandover(String handoverId,
      {required int newAssigneeId, required String note, String? deadline});
  Future<List<SubordinateTaskSummary>> subordinatesTaskOverview();

  /// Published tasks and the caller's own pending dispatch requests.
  Future<IssuedTasksResult> issuedTasks();

  /// Editing an approved task creates a PENDING change request. Editing a
  /// pending creation replaces its proposal but does not publish the task.
  Future<String> requestIssuedTaskEdit(IssuedTask original,
      {required String name,
      required String details,
      required String startDate,
      required String deadline,
      required String urgency,
      required String taskType,
      required List<int> assigneeIds});

  /// Pending creation: withdraw; published task: request approval to delete.
  Future<String> requestIssuedTaskDelete(IssuedTask original);

  /// 每日待办云端同步：按日期区间拉取，服务端按登录用户隔离。
  Future<List<DailyTodo>> dailyItems({String? from, String? to});
  Future<DailyTodo> createDailyItem(
      {required String date,
      required String title,
      String note = '',
      bool completed = false,
      int colorValue = DailyTodoColors.defaultColor,
      String? endDate,
      String? startTime,
      String? endTime,
      int sortOrder = 0});
  Future<DailyTodo> updateDailyItem(DailyTodo item);
  Future<void> deleteDailyItem(String id);
  Future<List<DispatchedTask>> dispatchedTasks();
  Future<List<TaskAssignment>> dispatchedAssignments(int taskId);
  Future<void> dispatchTask(
      {required String name,
      required String details,
      required String startDate,
      required String deadline,
      required String urgency,
      required List<int> assigneeIds});
  Future<void> inviteReview(int assignmentId);
  Future<void> reviewAssignment(
      int assignmentId, String result, String comment);
}
