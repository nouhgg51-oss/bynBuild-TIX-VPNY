import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sing_box/sing_box.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TixVpnApp());
}

class TixVpnApp extends StatelessWidget {
  const TixVpnApp({super.key});

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xFF9B7BFF);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Tix VPN',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: purple,
          brightness: Brightness.dark,
          surface: const Color(0xFF10101A),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0A12),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0A0A12),
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF191927),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class TixProfile {
  const TixProfile({required this.name, required this.connection});

  final String name;
  final String connection;

  String get protocol {
    final value = connection.trim();
    if (value.startsWith('{')) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) {
          final outbound = decoded['outbounds'];
          if (outbound is List && outbound.isNotEmpty && outbound.first is Map) {
            return (outbound.first['type'] ?? 'JSON').toString().toUpperCase();
          }
          return (decoded['type'] ?? 'JSON').toString().toUpperCase();
        }
      } catch (_) {}
      return 'JSON';
    }
    final uri = Uri.tryParse(value);
    return (uri?.scheme.isNotEmpty == true ? uri!.scheme : 'CONFIG').toUpperCase();
  }

  String get serverLabel {
    final value = connection.trim();
    if (value.startsWith('{')) return 'Sing-box JSON profile';
    final uri = Uri.tryParse(value);
    if (uri == null) return 'إعداد غير معروف';
    return uri.host.isEmpty ? 'رابط اتصال' : uri.host;
  }

  Map<String, dynamic> toJson() => {
        'format': 'TIX',
        'formatVersion': 1,
        'name': name,
        'connection': connection,
      };

  factory TixProfile.fromJson(Map<String, dynamic> json) {
    if (json['format'] != 'TIX' || json['formatVersion'] != 1) {
      throw const FormatException('إصدار ملف TIX غير مدعوم.');
    }
    final name = (json['name'] ?? '').toString().trim();
    final connection = (json['connection'] ?? '').toString().trim();
    if (name.isEmpty || connection.isEmpty) {
      throw const FormatException('اسم الإعداد أو بيانات الاتصال فارغة.');
    }
    _validateConnection(connection);
    return TixProfile(name: name, connection: connection);
  }
}

void _validateConnection(String value) {
  final trimmed = value.trim();
  if (trimmed.startsWith('{')) {
    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const FormatException('JSON غير صالح.');
    }
    if (decoded is! Map) {
      throw const FormatException('يجب أن يكون JSON كائناً.');
    }
    final hasOutbound = decoded['type'] is String || decoded['outbounds'] is List;
    if (!hasOutbound) {
      throw const FormatException('لم يتم العثور على نوع outbound أو outbounds.');
    }
    return;
  }
  final uri = Uri.tryParse(trimmed);
  const schemes = {
    'vless', 'vmess', 'trojan', 'ss', 'shadowsocks',
    'hysteria', 'hysteria2', 'hy2', 'tuic', 'anytls',
    'wireguard', 'wg', 'socks', 'socks5', 'socks5h',
    'socks4', 'http', 'https',
  };
  if (uri == null || !schemes.contains(uri.scheme.toLowerCase())) {
    throw const FormatException(
      'صيغة الرابط غير مدعومة. استخدم رابط بروتوكول مدعوماً أو JSON من sing-box.',
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _storageKey = 'tix_profiles_v2';
  final List<TixProfile> _profiles = [];
  int _selected = -1;
  bool _loading = true;
  bool _engineReady = false;
  bool _working = false;
  String? _engineError;
  StreamSubscription<dynamic>? _statusSubscription;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
    _initializeEngine();
  }

  @override
  void dispose() {
    _statusSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initializeEngine() async {
    try {
      await SingBox.instance.initialize(
        const SingBoxOptions(
          android: SingBoxAndroidOptions(notificationTitle: 'Tix VPN'),
        ),
      );
      if (!mounted) return;
      _statusSubscription = SingBox.instance.watchConnectionStatus().listen((_) {
        if (mounted) setState(() {});
      });
      setState(() {
        _engineReady = true;
        _engineError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _engineError = e.toString());
      _show('تعذر تهيئة محرك VPN: $e');
    }
  }

  Future<void> _loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _profiles.addAll(list.map((e) =>
            TixProfile.fromJson(Map<String, dynamic>.from(e as Map))));
      } catch (e) {
        if (mounted) _show('تعذر قراءة بعض ملفات الإعدادات: $e');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_profiles.map((p) => p.toJson()).toList()),
    );
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _editProfile({TixProfile? profile, int? index}) async {
    final result = await showDialog<TixProfile>(
      context: context,
      builder: (_) => ProfileDialog(profile: profile),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (index == null) {
        _profiles.add(result);
        _selected = _profiles.length - 1;
      } else {
        _profiles[index] = result;
      }
    });
    await _saveProfiles();
  }

  Future<void> _importProfile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['tix'],
        withData: true,
      );
      if (!mounted || result == null) return;
      final bytes = result.files.single.bytes;
      if (bytes == null) throw const FormatException('تعذر قراءة الملف.');
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) throw const FormatException('ملف TIX غير صالح.');
      final profile = TixProfile.fromJson(Map<String, dynamic>.from(decoded));
      setState(() {
        _profiles.add(profile);
        _selected = _profiles.length - 1;
      });
      await _saveProfiles();
      _show('تم استيراد ${profile.name}.');
    } catch (e) {
      _show('فشل استيراد الملف: $e');
    }
  }

  Future<void> _exportProfile() async {
    if (_selected < 0 || _selected >= _profiles.length) {
      _show('اختر ملف إعداد أولاً.');
      return;
    }
    try {
      final p = _profiles[_selected];
      final bytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(p.toJson()),
      );
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'تصدير ملف TIX',
        fileName: '${_safeName(p.name)}.tix',
        type: FileType.custom,
        allowedExtensions: ['tix'],
        bytes: bytes,
      );
      if (path != null) _show('تم تصدير ملف TIX.');
    } catch (e) {
      _show('تعذر التصدير: $e');
    }
  }

  String _safeName(String value) =>
      value.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Future<void> _deleteProfile(int index) async {
    if (SingBox.instance.status.isActive && index == _selected) {
      _show('أوقف الاتصال قبل حذف الإعداد المحدد.');
      return;
    }
    setState(() {
      _profiles.removeAt(index);
      if (_profiles.isEmpty) {
        _selected = -1;
      } else if (_selected >= _profiles.length) {
        _selected = _profiles.length - 1;
      } else if (_selected == index) {
        _selected = 0;
      } else if (_selected > index) {
        _selected--;
      }
    });
    await _saveProfiles();
  }

  Future<void> _toggleConnection() async {
    if (_working) return;
    if (!_engineReady) {
      _show(_engineError ?? 'محرك VPN ما زال قيد التهيئة.');
      return;
    }
    setState(() => _working = true);
    try {
      if (SingBox.instance.status.isActive) {
        await SingBox.instance.disconnect();
        _show('تم إيقاف الاتصال.');
      } else {
        if (_selected < 0 || _selected >= _profiles.length) {
          _show('اختر ملف اتصال أولاً.');
          return;
        }
        final profile = _profiles[_selected];
        _show('جارٍ التحقق من الإعداد وطلب إذن VPN...');
        await SingBox.instance.connect(profile.connection);
        _show('بدأ محرك الاتصال. تحقق من حالة الاتصال أدناه.');
      }
    } on SingBoxPermissionException {
      _show('لم يتم منح إذن VPN. وافق على نافذة أندرويد للمتابعة.');
    } on SingBoxException catch (e) {
      _show('خطأ من محرك الاتصال: ${e.message}');
    } catch (e) {
      _show('تعذر تنفيذ العملية: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = SingBox.instance.status.isActive;
    final selected = _selected >= 0 && _selected < _profiles.length
        ? _profiles[_selected]
        : null;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              Icon(Icons.bolt_rounded, color: Color(0xFFC4AEFF), size: 30),
              SizedBox(width: 8),
              Text('Tix VPN', style: TextStyle(fontWeight: FontWeight.w900)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'استيراد .tix',
              onPressed: _importProfile,
              icon: const Icon(Icons.file_open_rounded),
            ),
            IconButton(
              tooltip: 'تصدير .tix',
              onPressed: _exportProfile,
              icon: const Icon(Icons.ios_share_rounded),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(17, 8, 17, 28),
                  children: [
                    _hero(active),
                    const SizedBox(height: 16),
                    _engineStatus(),
                    const SizedBox(height: 21),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('ملفات الاتصال',
                              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                        ),
                        Text('${_profiles.length} ملفات',
                            style: const TextStyle(color: Colors.white60)),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          onPressed: () => _editProfile(),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_profiles.isEmpty)
                      _empty()
                    else
                      for (var i = 0; i < _profiles.length; i++)
                        _profileTile(_profiles[i], i),
                    const SizedBox(height: 17),
                    _connectionPanel(selected, active),
                    const SizedBox(height: 20),
                    _credits(),
                  ],
                ),
              ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _importProfile,
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('استيراد .tix'),
        ),
      ),
    );
  }

  Widget _hero(bool active) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [Color(0xFF392365), Color(0xFF1C1930), Color(0xFF171927)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        border: Border.all(color: const Color(0xFF9B7BFF).withValues(alpha: .35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('اتصالك. تحكمك.',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
          const SizedBox(height: 7),
          Text('نفق VPN عبر محرك sing-box.',
              style: TextStyle(color: Colors.white.withValues(alpha: .72))),
          const SizedBox(height: 24),
          Row(
            children: [
              const Icon(Icons.shield_moon_rounded, color: Color(0xFFCBB8FF), size: 34),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('TIX SECURE TUNNEL',
                    style: TextStyle(letterSpacing: 1.1, fontWeight: FontWeight.w800)),
              ),
              Icon(Icons.circle, size: 9,
                  color: active ? const Color(0xFF61D6A5) : const Color(0xFFFFC36A)),
              const SizedBox(width: 6),
              Text(active ? 'متصل' : 'غير متصل',
                  style: TextStyle(
                    color: active ? const Color(0xFF61D6A5) : const Color(0xFFFFD18A),
                    fontWeight: FontWeight.bold,
                  )),
            ],
          ),
        ],
      ),
    );
  }

  Widget _engineStatus() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF151521),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            _engineReady ? Icons.check_circle_rounded : Icons.sync_rounded,
            color: _engineReady ? const Color(0xFF61D6A5) : const Color(0xFFFFC36A),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _engineReady ? 'محرك sing-box جاهز' : 'تهيئة محرك VPN...',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(_engineReady ? 'READY' : 'INIT',
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _empty() => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF151521),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Column(
          children: [
            Icon(Icons.folder_open_rounded, size: 43, color: Color(0xFFAA91F5)),
            SizedBox(height: 10),
            Text('لا توجد إعدادات اتصال',
                style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 5),
            Text('أنشئ إعداداً أو استورد ملف .tix',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60)),
          ],
        ),
      );

  Widget _profileTile(TixProfile profile, int index) {
    final selected = index == _selected;
    return Card(
      color: selected ? const Color(0xFF29213F) : const Color(0xFF151521),
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        onTap: () {
          if (SingBox.instance.status.isActive) {
            _show('أوقف الاتصال قبل تغيير الإعداد.');
            return;
          }
          setState(() => _selected = index);
        },
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF9B7BFF).withValues(alpha: .18),
          child: Icon(Icons.hub_rounded, color: selected ? const Color(0xFFD2C3FF) : const Color(0xFFAA91F5)),
        ),
        title: Text(profile.name,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${profile.protocol} • ${profile.serverLabel}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') {
              _editProfile(profile: profile, index: index);
            }
            if (value == 'delete') {
              _deleteProfile(index);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('تعديل')),
            PopupMenuItem(value: 'delete', child: Text('حذف')),
          ],
        ),
      ),
    );
  }

  Widget _connectionPanel(TixProfile? profile, bool active) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF151521),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: .07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('لوحة الاتصال',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 13),
          Row(
            children: [
              const Icon(Icons.public_rounded, color: Color(0xFFB69CFF)),
              const SizedBox(width: 9),
              Expanded(
                child: Text(profile?.name ?? 'اختر ملف اتصال',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              StreamBuilder(
                stream: SingBox.instance.watchConnectionStatus(),
                builder: (context, snapshot) {
                  final label = snapshot.hasData
                      ? snapshot.data.toString().split('.').last
                      : (active ? 'نشط' : 'متوقف');
                  return Text(label,
                      style: TextStyle(
                        color: active ? const Color(0xFF61D6A5) : Colors.white60,
                        fontSize: 12,
                      ));
                },
              ),
            ],
          ),
          const SizedBox(height: 17),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton.icon(
              onPressed: _working || (!_engineReady && !active) ? null : _toggleConnection,
              icon: _working
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(active ? Icons.stop_rounded : Icons.power_settings_new_rounded),
              label: Text(
                _working ? 'جارٍ التنفيذ...' : active ? 'قطع الاتصال' : 'اتصال',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            'سيطلب أندرويد إذن إنشاء اتصال VPN عند أول تشغيل.',
            style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: .52)),
          ),
        ],
      ),
    );
  }

  Widget _credits() => Column(
        children: [
          Text('TIX VPN',
              style: TextStyle(
                color: Colors.white.withValues(alpha: .55),
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
              )),
          const SizedBox(height: 7),
          const Text('Telegram: @nouh_lcf',
              style: TextStyle(color: Colors.white60, fontSize: 12)),
          const Text('Instagram: @zentix_off',
              style: TextStyle(color: Colors.white60, fontSize: 12)),
          const SizedBox(height: 5),
          Text('© ${DateTime.now().year} Tix VPN',
              style: TextStyle(color: Colors.white.withValues(alpha: .35), fontSize: 11)),
        ],
      );
}


class ProfileDialog extends StatefulWidget {
  const ProfileDialog({super.key, this.profile});

  final TixProfile? profile;

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  static const _protocols = ['VLESS', 'VMess', 'Trojan', 'Shadowsocks', 'SSH / JSON'];
  static const _transports = ['TCP', 'WebSocket', 'gRPC'];
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _server;
  late final TextEditingController _port;
  late final TextEditingController _identity;
  late final TextEditingController _secret;
  late final TextEditingController _sni;
  late final TextEditingController _path;
  late final TextEditingController _host;
  late final TextEditingController _raw;
  late String _protocol;
  late String _transport;
  bool _tls = true;
  bool _advanced = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    _name = TextEditingController(text: profile?.name ?? '');
    _server = TextEditingController();
    _port = TextEditingController(text: '443');
    _identity = TextEditingController();
    _secret = TextEditingController();
    _sni = TextEditingController();
    _path = TextEditingController(text: '/');
    _host = TextEditingController();
    _raw = TextEditingController(text: profile?.connection ?? '');
    _protocol = 'VLESS';
    _transport = 'TCP';
    if (profile != null) {
      final value = profile.connection.trim();
      if (value.startsWith('{')) {
        _advanced = true;
        _protocol = 'SSH / JSON';
      } else {
        final uri = Uri.tryParse(value);
        final scheme = uri?.scheme.toLowerCase();
        if (scheme == 'vmess') {
          _protocol = 'VMess';
        } else if (scheme == 'trojan') {
          _protocol = 'Trojan';
        } else if (scheme == 'ss' || scheme == 'shadowsocks') {
          _protocol = 'Shadowsocks';
        } else if (scheme == 'vless') {
          _protocol = 'VLESS';
        } else {
          _advanced = true;
          _protocol = 'SSH / JSON';
        }
        if (uri != null) {
          _server.text = uri.host;
          if (uri.hasPort) _port.text = uri.port.toString();
          _identity.text = uri.userInfo;
          _secret.text = uri.userInfo;
          _tls = uri.queryParameters['security'] == 'tls' ||
              uri.queryParameters.containsKey('sni');
          _sni.text = uri.queryParameters['sni'] ?? '';
          _path.text = uri.queryParameters['path'] ?? '/';
          _host.text = uri.queryParameters['host'] ?? '';
          final net = uri.queryParameters['type'];
          if (net == 'ws') _transport = 'WebSocket';
          if (net == 'grpc') _transport = 'gRPC';
        }
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _port.dispose();
    _identity.dispose();
    _secret.dispose();
    _sni.dispose();
    _path.dispose();
    _host.dispose();
    _raw.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'هذا الحقل مطلوب' : null;

  String _transportValue() {
    switch (_transport) {
      case 'WebSocket':
        return 'ws';
      case 'gRPC':
        return 'grpc';
      default:
        return 'tcp';
    }
  }

  String _buildConnection() {
    final name = _name.text.trim();
    final server = _server.text.trim();
    final port = int.parse(_port.text.trim());
    final id = _identity.text.trim();
    final secret = _secret.text;
    final net = _transportValue();
    final params = <String, String>{
      'type': net,
      if (_tls) 'security': 'tls',
      if (_tls && _sni.text.trim().isNotEmpty) 'sni': _sni.text.trim(),
      if (net == 'ws' && _path.text.trim().isNotEmpty) 'path': _path.text.trim(),
      if (net == 'ws' && _host.text.trim().isNotEmpty) 'host': _host.text.trim(),
      if (net == 'grpc' && _path.text.trim().isNotEmpty)
        'serviceName': _path.text.trim().replaceFirst('/', ''),
    };

    switch (_protocol) {
      case 'VLESS':
        if (id.isEmpty) throw const FormatException('أدخل UUID الخاص بـ VLESS.');
        return Uri(
          scheme: 'vless',
          userInfo: id,
          host: server,
          port: port,
          queryParameters: {'encryption': 'none', ...params},
          fragment: name,
        ).toString();
      case 'VMess':
        if (id.isEmpty) throw const FormatException('أدخل UUID الخاص بـ VMess.');
        final vmess = <String, dynamic>{
          'v': '2',
          'ps': name,
          'add': server,
          'port': port.toString(),
          'id': id,
          'aid': '0',
          'scy': 'auto',
          'net': net,
          'type': 'none',
          'host': _host.text.trim(),
          'path': _path.text.trim(),
          'tls': _tls ? 'tls' : '',
          'sni': _sni.text.trim(),
        };
        return 'vmess://${base64.encode(utf8.encode(jsonEncode(vmess)))}';
      case 'Trojan':
        if (secret.isEmpty) throw const FormatException('أدخل كلمة مرور Trojan.');
        return Uri(
          scheme: 'trojan',
          userInfo: secret,
          host: server,
          port: port,
          queryParameters: params,
          fragment: name,
        ).toString();
      case 'Shadowsocks':
        if (id.isEmpty || secret.isEmpty) {
          throw const FormatException('أدخل طريقة التشفير وكلمة المرور بصيغة method:password في خانة الهوية.');
        }
        final encodedCredentials =
            base64.encode(utf8.encode('$id:$secret')).replaceAll('=', '');
        final userPass = Uri.encodeComponent(encodedCredentials);
        final host = server.contains(':') && !server.startsWith('[')
            ? '[$server]'
            : server;
        return 'ss://$userPass@$host:$port#${Uri.encodeComponent(name)}';
      default:
        return _raw.text.trim();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rawMode = _advanced || _protocol == 'SSH / JSON';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.profile == null ? 'منشئ الكونفيج' : 'تعديل الكونفيج'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'اسم الكونفيج',
                      prefixIcon: Icon(Icons.drive_file_rename_outline),
                    ),
                    validator: _required,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _protocol,
                    decoration: const InputDecoration(
                      labelText: 'البروتوكول',
                      prefixIcon: Icon(Icons.hub_outlined),
                    ),
                    items: _protocols
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) => setState(() {
                      _protocol = v ?? 'VLESS';
                      _advanced = _protocol == 'SSH / JSON';
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (!rawMode) ...[
                    TextFormField(
                      controller: _server,
                      decoration: const InputDecoration(
                        labelText: 'عنوان السيرفر / IP',
                        prefixIcon: Icon(Icons.dns_outlined),
                      ),
                      validator: _required,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Port',
                        prefixIcon: Icon(Icons.numbers_rounded),
                      ),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        return n == null || n < 1 || n > 65535
                            ? 'أدخل منفذاً بين 1 و65535'
                            : null;
                      },
                    ),
                    const SizedBox(height: 10),
                    if (_protocol == 'VLESS' || _protocol == 'VMess')
                      TextFormField(
                        controller: _identity,
                        decoration: const InputDecoration(labelText: 'UUID'),
                        validator: _required,
                      ),
                    if (_protocol == 'Trojan')
                      TextFormField(
                        controller: _secret,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'كلمة المرور'),
                        validator: _required,
                      ),
                    if (_protocol == 'Shadowsocks') ...[
                      TextFormField(
                        controller: _identity,
                        decoration: const InputDecoration(
                          labelText: 'Method (مثال: chacha20-ietf-poly1305)',
                        ),
                        validator: _required,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _secret,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'كلمة المرور'),
                        validator: _required,
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (_protocol != 'Shadowsocks')
                      DropdownButtonFormField<String>(
                      value: _transport,
                      decoration: const InputDecoration(labelText: 'نوع النقل'),
                      items: _transports
                          .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                          .toList(),
                      onChanged: (v) => setState(() => _transport = v ?? 'TCP'),
                    ),
                    const SizedBox(height: 8),
                    if (_protocol != 'Shadowsocks')
                      SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('TLS'),
                      subtitle: const Text('تفعيل TLS عند دعم الخادم له'),
                      value: _tls,
                      onChanged: (v) => setState(() => _tls = v),
                    ),
                    if (_tls && _protocol != 'Shadowsocks')
                      TextFormField(
                        controller: _sni,
                        decoration: const InputDecoration(
                          labelText: 'SNI / Server Name (اختياري)',
                        ),
                      ),
                    if (_protocol != 'Shadowsocks' && _transport != 'TCP') ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _path,
                        decoration: InputDecoration(
                          labelText: _transport == 'gRPC'
                              ? 'gRPC Service Name'
                              : 'WebSocket Path',
                        ),
                      ),
                      if (_transport == 'WebSocket') ...[
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _host,
                          decoration: const InputDecoration(
                            labelText: 'WebSocket Host Header (اختياري)',
                          ),
                        ),
                      ],
                    ],
                  ] else ...[
                    TextFormField(
                      controller: _raw,
                      minLines: 7,
                      maxLines: 12,
                      decoration: const InputDecoration(
                        labelText: 'Sing-box outbound / config JSON',
                        hintText: '{"type":"ssh", ...}',
                        alignLabelWithHint: true,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return 'أدخل JSON';
                        try {
                          _validateConnection(v);
                          return null;
                        } catch (e) {
                          return e.toString().replaceFirst('FormatException: ', '');
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'لإعداد SSH أو إعدادات متقدمة، الصق JSON متوافقاً مع إصدار sing-box المدمج. لا يتم اختراع بيانات السيرفر؛ أدخل بيانات خادم تملكه أو لديك إذن باستخدامه.',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _advanced = !_advanced;
                        if (_advanced) {
                          _protocol = 'SSH / JSON';
                        } else if (_protocol == 'SSH / JSON') {
                          _protocol = 'VLESS';
                        }
                      }),
                      icon: Icon(rawMode ? Icons.tune_rounded : Icons.code_rounded),
                      label: Text(rawMode ? 'العودة للمنشئ المبسط' : 'إعداد متقدم JSON'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              try {
                final connection = rawMode ? _raw.text.trim() : _buildConnection();
                _validateConnection(connection);
                Navigator.pop(
                  context,
                  TixProfile(name: _name.text.trim(), connection: connection),
                );
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('تعذر إنشاء الكونفيج: $e')),
                );
              }
            },
            icon: const Icon(Icons.build_circle_outlined),
            label: const Text('إنشاء وحفظ'),
          ),
        ],
      ),
    );
  }
}
