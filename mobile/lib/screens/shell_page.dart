import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show setEquals;
import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/task_read_tracker.dart';
import 'home_page.dart';
import 'view_page.dart';
import 'logs_page.dart';
import 'task_map_page.dart';
import 'profile_page.dart';

/// 主导航：首页、公司、日志、AI地图、我的。
/// 仅任务清单保留蓝色未读提示；下属动态不再显示问题红点。
class ShellPage extends StatefulWidget {
  final AppState app;
  const ShellPage({super.key, required this.app});
  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> with WidgetsBindingObserver {
  int _index = 0;
  // Keep visited main sections mounted so their nested navigation state
  // (selected company tab and horizontal scroll offset) survives tab changes.
  final Set<int> _visitedMainTabs = <int>{0};
  bool _loadingTasks = false;
  Set<int> _unreadTaskIds = <int>{};
  final Set<int> _openedThisSession = <int>{};
  late final TaskReadTracker _taskReads;
  Timer? _badgeRefreshTimer;

  bool get _canUseTasks => widget.app.user?.canUseTasks ?? false;

  static const labels = ['首页', '公司', '日志', 'AI地图', '我的'];
  static const icons = [
    Icons.home_outlined,
    Icons.business_center_outlined,
    Icons.edit_note_outlined,
    Icons.bubble_chart_outlined,
    Icons.face_outlined,
  ];
  static const selectedIcons = [
    Icons.home_rounded,
    Icons.business_center_rounded,
    Icons.edit_note_rounded,
    Icons.bubble_chart_rounded,
    Icons.face_rounded,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _taskReads = TaskReadTracker(widget.app.user?.id ?? 0);
    _refreshTaskCount();
    _startBadgePolling();
  }

  void _startBadgePolling() {
    if (_badgeRefreshTimer != null || !_canUseTasks) return;
    _badgeRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _refreshTaskCount();
    });
  }

  Future<void> _refreshTaskCount() async {
    if (!_canUseTasks || _loadingTasks) return;
    _loadingTasks = true;
    try {
      final tasks = await widget.app.repo.tasks(personal: false);
      final unread = await _taskReads.unreadIds(tasks);
      unread.removeAll(_openedThisSession);
      if (mounted && !setEquals(_unreadTaskIds, unread)) {
        setState(() => _unreadTaskIds = unread);
      }
    } catch (_) {
      // 网络错误不会把已显示的未读数错误清零。
    } finally {
      _loadingTasks = false;
    }
  }

  void _onTaskViewed(int assignmentId) {
    if (assignmentId <= 0) return;
    _openedThisSession.add(assignmentId);
    if (_unreadTaskIds.contains(assignmentId)) {
      setState(
          () => _unreadTaskIds = {..._unreadTaskIds}..remove(assignmentId));
    }
    unawaited(_taskReads.markViewed(assignmentId).catchError((Object _) {
      // 本地写入失败时不伪造同步成功。
    }));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startBadgePolling();
      _refreshTaskCount();
    } else {
      _badgeRefreshTimer?.cancel();
      _badgeRefreshTimer = null;
    }
  }

  @override
  void dispose() {
    _badgeRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _selectMainTab(int index) {
    if (index < 0 || index >= labels.length) return;
    if (_index != index || !_visitedMainTabs.contains(index)) {
      setState(() {
        _index = index;
        _visitedMainTabs.add(index);
      });
    }
    if (index == 1) _refreshTaskCount();
  }

  Widget _mainPage(int index) {
    if (!_visitedMainTabs.contains(index)) {
      return SizedBox.shrink(key: ValueKey('main_tab_placeholder_$index'));
    }
    switch (index) {
      case 0:
        return HomePage(
          key: const PageStorageKey<String>('main_home_page'),
          app: widget.app,
          onTaskViewed: _onTaskViewed,
          onTab: _selectMainTab,
        );
      case 1:
        return ViewPage(
          key: const PageStorageKey<String>('main_company_page'),
          app: widget.app,
          unreadTaskIds: _unreadTaskIds,
          onTaskViewed: _onTaskViewed,
          onRefreshTasks: _refreshTaskCount,
        );
      case 2:
        return LogsPage(
          key: const PageStorageKey<String>('main_logs_page'),
          app: widget.app,
        );
      case 3:
        return TaskMapPage(
          key: const PageStorageKey<String>('main_task_map_page'),
          app: widget.app,
        );
      case 4:
        return ProfilePage(
          key: const PageStorageKey<String>('main_profile_page'),
          app: widget.app,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // IndexedStack keeps visited sections alive. Switching to Logs/Profile
        // no longer disposes ViewPage, so its selected sub-tab and scroll offset
        // are restored exactly where the user left them.
        child: IndexedStack(
          index: _index,
          children: List<Widget>.generate(labels.length, _mainPage),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(top: BorderSide(color: Palette.divider)),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(23)),
          boxShadow: [
            BoxShadow(
                color: Palette.primary.withValues(alpha: .07),
                blurRadius: 20,
                offset: const Offset(0, -4))
          ],
        ),
        child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Row(children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                      child: InkWell(
                    key: Key('nav_$i'),
                    borderRadius: BorderRadius.circular(19),
                    onTap: () => _selectMainTab(i),
                    child: Semantics(
                      button: true,
                      selected: _index == i,
                      label: labels[i],
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 46,
                          height: 34,
                          decoration: BoxDecoration(
                              color: _index == i
                                  ? Palette.rose
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(17)),
                          child: Icon(
                            _index == i ? selectedIcons[i] : icons[i],
                            color:
                                _index == i ? Palette.primary : Palette.muted,
                            size: 22,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(labels[i],
                            maxLines: 1,
                            style: TextStyle(
                              color:
                                  _index == i ? Palette.primary : Palette.muted,
                              fontSize: 11,
                              fontWeight: _index == i
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                            )),
                        const SizedBox(height: 2),
                      ]),
                    ),
                  )),
              ]),
            )),
      ),
    );
  }
}
