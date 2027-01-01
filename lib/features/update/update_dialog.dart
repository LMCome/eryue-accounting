import 'package:material_ui/material_ui.dart';

import '../../core/app_updater.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';

enum _UpdatePhase { idle, downloading, ready, awaitingPermission, error }

/// 强制更新弹窗：不可关闭、仅一个主按钮；下载/校验/安装权限引导都在本弹窗内完成。
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({
    super.key,
    required this.info,
    required this.currentVersionName,
    required this.currentVersionCode,
  });

  final UpdateInfo info;
  final String currentVersionName;
  final int currentVersionCode;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> with WidgetsBindingObserver {
  _UpdatePhase _phase = _UpdatePhase.idle;
  String? _filePath;
  String _status = '';
  int _received = 0;
  int _total = 0;
  bool _handlingInstall = false;
  int _lastPaintMs = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _total = widget.info.size;
    _loadCached();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCached() async {
    final path = await AppUpdater.cachedValidPath(widget.info);
    if (!mounted || path == null) return;
    setState(() {
      _filePath = path;
      _phase = _UpdatePhase.ready;
      _status = '更新包已下载完成，点击「立即更新」继续安装';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_phase == _UpdatePhase.awaitingPermission) {
      _resumeAfterPermission();
    }
  }

  Future<void> _resumeAfterPermission() async {
    final can = await NativeBridge.canRequestPackageInstalls();
    if (!mounted) return;
    if (can) {
      await _tryInstall();
    } else {
      setState(() {
        _status = '尚未允许安装未知应用，请点击「立即更新」重新授权';
      });
    }
  }

  Future<void> _onPrimaryPressed() async {
    switch (_phase) {
      case _UpdatePhase.downloading:
        return;
      case _UpdatePhase.idle:
      case _UpdatePhase.error:
        await _startDownload();
        break;
      case _UpdatePhase.ready:
      case _UpdatePhase.awaitingPermission:
        await _tryInstall();
        break;
    }
  }

  Future<void> _startDownload() async {
    setState(() {
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = widget.info.size;
      _status = '正在连接下载线路…';
    });
    try {
      final path = await AppUpdater.downloadApk(
        widget.info,
        onProgress: (received, total) {
          if (!mounted) return;
          final now = DateTime.now().millisecondsSinceEpoch;
          final isFinal = total > 0 && received >= total;
          if (!isFinal && now - _lastPaintMs < 100) return;
          _lastPaintMs = now;
          setState(() {
            _received = received;
            if (total > 0) _total = total;
          });
        },
      );
      if (!mounted) return;
      await AppUpdater.savePending(widget.info, path);
      if (!mounted) return;
      setState(() {
        _filePath = path;
        _phase = _UpdatePhase.ready;
        _status = '下载完成，正在打开系统安装界面…';
      });
      await _tryInstall();
    } on UpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _status = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _status = '更新出错，请点击重试';
      });
    }
  }

  Future<void> _tryInstall() async {
    final path = _filePath;
    if (path == null || _handlingInstall) return;
    _handlingInstall = true;
    try {
      final can = await NativeBridge.canRequestPackageInstalls();
      if (!mounted) return;
      if (!can) {
        setState(() {
          _phase = _UpdatePhase.awaitingPermission;
          _status = '请先允许本应用安装未知应用，返回后自动继续安装';
        });
        await NativeBridge.openInstallPermissionSettings();
        return;
      }
      setState(() {
        _phase = _UpdatePhase.ready;
        _status = '下载完成，请在系统安装界面点击“安装”';
      });
      final ok = await NativeBridge.installApk(path);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _status = '无法启动安装界面，请点击「立即更新」重试';
        });
      }
    } finally {
      _handlingInstall = false;
    }
  }

  String _mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = scheme.surface;
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final notes = widget.info.notes.trim().isEmpty ? '稳定性与体验优化' : widget.info.notes.trim();

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(theme, ink, muted, isDark),
                        const SizedBox(height: 18),
                        _versionCompare(theme, ink, muted, isDark),
                        const SizedBox(height: 16),
                        _notesBlock(theme, ink, muted, isDark, notes),
                        if (_phase == _UpdatePhase.downloading || _phase == _UpdatePhase.error || _phase == _UpdatePhase.awaitingPermission) ...[
                          const SizedBox(height: 16),
                          _progressArea(theme, ink, muted),
                        ] else if (_status.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _statusLine(muted),
                        ],
                        const SizedBox(height: 20),
                        _primaryButton(theme),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ThemeData theme, Color ink, Color muted, bool isDark) {
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF24366E) : AppColors.blueSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(Icons.system_update_rounded, color: AppColors.blue, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('发现新版本', style: AppTheme.cjkTitleStyle(fontSize: 23, color: ink, letterSpacing: 0.6)),
              const SizedBox(height: 2),
              Text(
                'v${widget.info.versionName}',
                style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.blue, height: 1.1),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF4A2D1E) : AppColors.lemonSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '强制更新',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: isDark ? const Color(0xFFFFDCC8) : const Color(0xFF7A4B00),
            ),
          ),
        ),
      ],
    );
  }

  Widget _versionCompare(ThemeData theme, Color ink, Color muted, bool isDark) {
    final chipBg = isDark ? const Color(0xFF262C3D) : AppColors.paper;
    Widget item(String label, String value, {bool highlight = false}) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: highlight ? (isDark ? const Color(0xFF24366E) : AppColors.blueSoft) : chipBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: highlight ? AppColors.blue : muted)),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: AppTheme.numberStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: highlight ? (isDark ? const Color(0xFFD9E3FF) : AppColors.blueDark) : ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        item('当前版本', 'v${widget.currentVersionName} (${widget.currentVersionCode})'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.arrow_forward_rounded, size: 18, color: muted),
        ),
        item('新版本', 'v${widget.info.versionName} (${widget.info.versionCode})', highlight: true),
      ],
    );
  }

  Widget _notesBlock(ThemeData theme, Color ink, Color muted, bool isDark, String notes) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('更新内容', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ink)),
            if (widget.info.sizeLabel.isNotEmpty) ...[
              const Spacer(),
              Text('安装包 ${widget.info.sizeLabel}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted)),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 156),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF262C3D) : AppColors.paper,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: isDark ? const Color(0xFF30384B) : AppColors.line),
          ),
          child: SingleChildScrollView(
            child: Text(
              notes,
              style: TextStyle(fontSize: 14, height: 1.55, fontWeight: FontWeight.w600, color: ink),
            ),
          ),
        ),
      ],
    );
  }

  Widget _progressArea(ThemeData theme, Color ink, Color muted) {
    final percent = _total > 0 ? (_received * 100 / _total).clamp(0, 100).toInt() : 0;
    final downloading = _phase == _UpdatePhase.downloading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (downloading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null,
              minHeight: 10,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              valueColor: const AlwaysStoppedAnimation(AppColors.blue),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _received > 0 ? '${_mb(_received)} / ${_mb(_total)} MB' : '正在连接下载线路…',
                  style: AppTheme.numberStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
                ),
              ),
              Text(
                '$percent%',
                style: AppTheme.numberStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.blue),
              ),
            ],
          ),
        ],
        if (_phase == _UpdatePhase.error || _phase == _UpdatePhase.awaitingPermission) _statusLine(muted),
      ],
    );
  }

  Widget _statusLine(Color muted) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            _phase == _UpdatePhase.error
                ? Icons.error_outline_rounded
                : _phase == _UpdatePhase.awaitingPermission
                    ? Icons.info_outline_rounded
                    : Icons.check_circle_outline_rounded,
            size: 16,
            color: _phase == _UpdatePhase.error ? AppColors.danger : muted,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _status,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: _phase == _UpdatePhase.error ? AppColors.danger : muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton(ThemeData theme) {
    final downloading = _phase == _UpdatePhase.downloading;
    final percent = _total > 0 ? (_received * 100 / _total).clamp(0, 100).toInt() : 0;
    final String label;
    final IconData icon;
    if (downloading) {
      label = _received > 0 ? '正在下载 $percent%' : '正在下载…';
      icon = Icons.downloading_rounded;
    } else if (_phase == _UpdatePhase.error) {
      label = '重试';
      icon = Icons.refresh_rounded;
    } else {
      label = '立即更新';
      icon = Icons.download_rounded;
    }
    return FilledButton.icon(
      onPressed: downloading ? null : _onPrimaryPressed,
      icon: Icon(icon, size: 20),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        disabledBackgroundColor: theme.colorScheme.primary.withValues(alpha: 0.55),
        disabledForegroundColor: Colors.white,
      ),
    );
  }
}
