import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../providers.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _server;
  late final TextEditingController _username;
  final _password = TextEditingController();
  bool _obscure = true;
  bool _checking = false;
  String? _serverCheck;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(text: 'https://120.27.209.119');
    _username = TextEditingController(text: 'me');
    Future.microtask(() async {
      final store = ref.read(secureStoreProvider);
      final oldServer = await store.serverUrl;
      final oldUser = await store.username;
      if (!mounted) return;
      if (oldServer != null && oldServer.isNotEmpty) _server.text = oldServer;
      if (oldUser != null && oldUser.isNotEmpty) _username.text = oldUser;
    });
  }

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final server = normalizeServerUrl(_server.text);
    if (server.isEmpty) {
      showAppSnack(context, '请先填写服务器地址', error: true);
      return;
    }
    setState(() {
      _checking = true;
      _serverCheck = null;
    });
    try {
      final result = await ref.read(apiClientProvider).health(server);
      if (!mounted) return;
      setState(() {
        _serverCheck = '连接正常 · ${result['version'] ?? ''} · ${result['database'] == 'ok' ? '数据库正常' : '数据库异常'}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _serverCheck = e is ApiException ? e.message : '无法连接服务器');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final serverUrl = normalizeServerUrl(_server.text);
    final store = ref.read(secureStoreProvider);
    final oldServer = await store.serverUrl;
    final hasLocal = await ref.read(dbProvider).hasLocalBusinessData();
    var clearLocalFirst = false;
    if (hasLocal && oldServer != null && oldServer.isNotEmpty && normalizeServerUrl(oldServer) != serverUrl) {
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('要连接新的服务器'),
          content: const Text(
            '本机已有账本数据，而服务器地址发生了变化。请选择如何处理本机数据：\n\n'
            '• 拉取服务器数据：清空本机账本，以新服务器为准\n'
            '• 保留本机并同步：保留本机账本，把未同步记录推送到新服务器',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, 'merge'), child: const Text('保留本机并同步')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'snapshot'), child: const Text('拉取服务器数据')),
          ],
        ),
      );
      if (choice == null) return;
      clearLocalFirst = choice == 'snapshot';
    }
    try {
      await ref.read(sessionProvider.notifier).login(
            serverUrl: serverUrl,
            username: _username.text.trim(),
            password: _password.text,
            clearLocalFirst: clearLocalFirst,
          );
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      showAppSnack(context, '登录失败，请检查服务器地址与网络', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = ref.watch(sessionProvider).busy;
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            top: -120,
            right: -90,
            child: _Blob(color: AppColors.blue.withValues(alpha: 0.14), size: 300),
          ),
          Positioned(
            top: 96,
            right: 34,
            child: _Blob(color: AppColors.lemon.withValues(alpha: 0.55), size: 74),
          ),
          Positioned(
            top: 280,
            left: -90,
            child: _Blob(color: AppColors.tangerine.withValues(alpha: 0.12), size: 200),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const MascotImage(size: 116),
                            const SizedBox(width: 2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '贰月记账',
                                    style: AppTheme.cjkTitleStyle(
                                      fontSize: 35,
                                      color: theme.brightness == Brightness.dark ? Colors.white : AppColors.ink,
                                      letterSpacing: 1.6,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: AppColors.lemon,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      '只记自己的账',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.ink),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        SoftCard(
                          shadow: false,
                          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(color: AppColors.blueSoft, borderRadius: BorderRadius.circular(12)),
                                    child: Icon(Icons.lock_open_rounded, color: scheme.primary, size: 20),
                                  ),
                                  const SizedBox(width: 10),
                                  Text('登录账本', style: theme.textTheme.titleLarge),
                                ],
                              ),
                              const SizedBox(height: 18),
                              TextFormField(
                                controller: _server,
                                keyboardType: TextInputType.url,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: '服务器地址',
                                  hintText: 'https://120.27.209.119',
                                  prefixIcon: Icon(Icons.dns_outlined),
                                ),
                                validator: (v) {
                                  if (v == null || normalizeServerUrl(v).isEmpty) return '请填写服务器地址';
                                  final s = normalizeServerUrl(v);
                                  if (!s.startsWith('http://') && !s.startsWith('https://')) return '地址格式不正确';
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _username,
                                      textInputAction: TextInputAction.next,
                                      decoration: const InputDecoration(
                                        labelText: '用户名',
                                        prefixIcon: Icon(Icons.person_outline_rounded),
                                      ),
                                      validator: (v) => (v == null || v.trim().isEmpty) ? '请填写用户名' : null,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    height: 54,
                                    child: OutlinedButton(
                                      onPressed: _checking ? null : _testConnection,
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        backgroundColor: AppColors.blueSoft.withValues(alpha: 0.65),
                                        side: BorderSide.none,
                                        foregroundColor: AppColors.blueDark,
                                      ),
                                      child: _checking
                                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                          : const Text('测试连接', style: TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                ],
                              ),
                              if (_serverCheck != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8, left: 4),
                                  child: Text(
                                    _serverCheck!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: _serverCheck!.startsWith('连接正常') ? AppColors.success : scheme.error,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _password,
                                obscureText: _obscure,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => busy ? null : _submit(),
                                decoration: InputDecoration(
                                  labelText: '密码',
                                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(() => _obscure = !_obscure),
                                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  ),
                                ),
                                validator: (v) => (v == null || v.isEmpty) ? '请填写密码' : null,
                              ),
                              const SizedBox(height: 20),
                              FilledButton(
                                onPressed: busy ? null : _submit,
                                child: busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                      )
                                    : const Text('进入贰月记账'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
