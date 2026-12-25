import 'package:material_ui/material_ui.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../widgets/task_unread_badge.dart';
import 'tasks_page.dart';
import 'calendar_page.dart';
import 'stats_page.dart';
import 'subordinates_page.dart';
import 'dispatch_page.dart';
import 'dispatch_review_page.dart';
import 'crm_customers_page.dart';
import 'employee_archive_page.dart';
import '../crm/crm_models.dart';

/// 公司工作区：顶部采用媒体应用式横向导航，所有业务入口保持同一层级。
class ViewPage extends StatefulWidget {
  final AppState app;
  final VoidCallback? onRefreshTasks;
  final Set<int> unreadTaskIds;
  final ValueChanged<int>? onTaskViewed;
  const ViewPage(
      {super.key,
      required this.app,
      this.onRefreshTasks,
      this.unreadTaskIds = const <int>{},
      this.onTaskViewed});
  @override
  State<ViewPage> createState() => _ViewPageState();
}

class _ViewPageState extends State<ViewPage> {
  bool get canViewTeam => const ['FOUNDER', 'DEPT_MANAGER', 'TEAM_LEADER']
      .contains(widget.app.user?.role);
  int selected = 0;
  // Lazily create company sections once, then keep them mounted in the stack.
  final Set<int> _visitedCompanyTabs = <int>{0};
  int revision = 0;
  bool openingCreate = false;
  bool focusIssuedAfterCreate = false;
  bool _canScrollMore = true;
  final ScrollController _tabsController = ScrollController();
  static const tabs = ['日历视图', '任务清单', '下属动态', '统计看板', '客户CRM', '人员档案'];
  late final List<GlobalKey> _tabKeys =
      List<GlobalKey>.generate(tabs.length, (_) => GlobalKey());
  static const double _tabWidth = 108;

  List<int> get _visibleTabs => [
        0,
        1,
        2,
        3,
        4,
        if (CrmAccess.forUser(widget.app.user).employees) 5,
      ];

  @override
  void initState() {
    super.initState();
    _tabsController.addListener(_updateScrollHint);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollHint());
  }

  void _updateScrollHint() {
    if (!mounted || !_tabsController.hasClients) return;
    final position = _tabsController.position;
    final more = position.maxScrollExtent - position.pixels > 3;
    if (more != _canScrollMore) setState(() => _canScrollMore = more);
  }

  @override
  void dispose() {
    _tabsController.removeListener(_updateScrollHint);
    _tabsController.dispose();
    super.dispose();
  }

  void _ensureTabVisible(int index) {
    if (index < 0 || index >= _tabKeys.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _tabKeys[index].currentContext;
      if (targetContext == null) return;
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.5,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _createTask() async {
    if (openingCreate) return;
    setState(() => openingCreate = true);
    try {
      final submitted =
          await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
        builder: (_) => DispatchPage(app: widget.app),
      ));
      if (mounted && submitted == true) {
        widget.onRefreshTasks?.call();
        setState(() {
          revision++;
          selected = 1;
          _visitedCompanyTabs.add(1);
          focusIssuedAfterCreate = true;
        });
        _ensureTabVisible(1);
      }
    } finally {
      if (mounted) setState(() => openingCreate = false);
    }
  }

  Future<void> _openDispatchReviews() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => DispatchReviewPage(app: widget.app),
    ));
    if (!mounted) return;
    widget.onRefreshTasks?.call();
    setState(() => revision++);
  }

  void _selectTab(int index) {
    setState(() {
      selected = index;
      _visitedCompanyTabs.add(index);
      focusIssuedAfterCreate = false;
    });
    _ensureTabVisible(index);
    if (index == 1) widget.onRefreshTasks?.call();
  }

  Widget _companyTab(int index) {
    final active = selected == index;
    return SizedBox(
      key: _tabKeys[index],
      width: _tabWidth,
      height: 48,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
            child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('company_tab_$index'),
            onTap: () => _selectTab(index),
            child: Semantics(
              key: ValueKey('company_tab_semantics_$index'),
              container: true,
              button: true,
              selected: active,
              label: tabs[index],
              child: Column(children: [
                Expanded(
                    child: Center(
                        child: Text(tabs[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active ? Palette.deep : Palette.muted,
                              fontSize: 13,
                              fontWeight:
                                  active ? FontWeight.w900 : FontWeight.w700,
                            )))),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: active ? 25 : 0,
                  height: 3,
                  decoration: BoxDecoration(
                      color: Palette.primary,
                      borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(height: 2),
              ]),
            ),
          ),
        )),
        if (index == 1 && widget.unreadTaskIds.isNotEmpty)
          Positioned(
              top: 1,
              right: 17,
              child: IgnorePointer(
                  child: TaskUnreadBadge(
                badgeKey: const Key('task_tab_unread_badge'),
                count: widget.unreadTaskIds.length,
              ))),
      ]),
    );
  }

  Widget? _topAction() {
    if (canViewTeam && (selected == 1 || selected == 2)) {
      return TextButton(
          style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          onPressed: _openDispatchReviews,
          child: const Text('派发审核'));
    }
    if (selected == 0) {
      return TextButton(
          style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => CalendarPage(
                      app: widget.app,
                      initialMode: 3,
                      onTaskViewed: widget.onTaskViewed))),
          child: const Text('甘特图'));
    }
    return null;
  }

  Widget _companyPage(int index) {
    if (!_visitedCompanyTabs.contains(index)) {
      return SizedBox.shrink(
        key: ValueKey('company_page_placeholder_$index'),
      );
    }
    switch (index) {
      case 0:
        return CalendarPage(
          key: ValueKey('calendar_$revision'),
          app: widget.app,
          embedded: true,
          onTaskViewed: widget.onTaskViewed,
        );
      case 1:
        return TasksPage(
          key: ValueKey('tasks_${revision}_$focusIssuedAfterCreate'),
          app: widget.app,
          initiallyIssued: focusIssuedAfterCreate,
          unreadTaskIds: widget.unreadTaskIds,
          onTaskViewed: widget.onTaskViewed,
        );
      case 2:
        return SubordinatesPage(
          key: ValueKey('team_$revision'),
          app: widget.app,
        );
      case 3:
        return StatsPage(
          key: ValueKey('stats_$revision'),
          app: widget.app,
        );
      case 4:
        return CrmCustomersPage(
          key: const PageStorageKey<String>('company_crm_customers'),
          app: widget.app,
        );
      case 5:
        return EmployeeArchivePage(
          key: const PageStorageKey<String>('company_employee_archive'),
          app: widget.app,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = _topAction();
    return Scaffold(
      backgroundColor: Palette.paper,
      floatingActionButton:
          (widget.app.user?.canUseTasks ?? false) && selected <= 3
              ? FloatingActionButton.extended(
                  key: const Key('view_create_task'),
                  heroTag: 'pandora_view_create_task',
                  onPressed: openingCreate ? null : _createTask,
                  backgroundColor: Palette.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(23)),
                  icon: const Icon(Icons.add, size: 22),
                  label: const Text('创建任务',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                )
              : null,
      body: Column(children: [
        if (action != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 1, 12, 0),
              child: Align(alignment: Alignment.centerRight, child: action)),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
          child: SizedBox(
              width: double.infinity,
              height: 48,
              child: Stack(children: [
                Positioned.fill(
                  child: SingleChildScrollView(
                    key: const Key('company_tabs_scroll'),
                    controller: _tabsController,
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    clipBehavior: Clip.none,
                    child: Row(children: [
                      for (final index in _visibleTabs) _companyTab(index),
                    ]),
                  ),
                ),
                if (_canScrollMore)
                  Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                          child: Container(
                        key: const Key('company_tabs_more_hint'),
                        width: 38,
                        alignment: Alignment.centerRight,
                        decoration: BoxDecoration(
                            gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Palette.paper.withValues(alpha: 0),
                            Palette.paper
                          ],
                        )),
                        child: const Icon(Icons.chevron_right_rounded,
                            size: 23, color: Palette.muted),
                      ))),
              ])),
        ),
        const SizedBox(height: 7),
        Expanded(
          // Keep every visited company section alive. This preserves CRM filters,
          // list position, form state and each section's own scroll position.
          child: IndexedStack(
            index: selected,
            children: List<Widget>.generate(tabs.length, _companyPage),
          ),
        ),
      ]),
    );
  }
}
