import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio_background/just_audio_background.dart';
import 'dart:async';
import 'dart:convert';
import 'package:just_audio/just_audio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'extra_features.dart';
import 'tournament_pro.dart';
import 'auth_page.dart';
import 'home_page.dart';

const String baseUrl = 'https://mutolaaxona-backend.onrender.com';
const Color kBrandOrange = Color(0xFFFF8C42);
const Color kBrandDeepOrange = Color(0xFFE65C1C);

// Mehmon rejimi (tizimga kirmagan foydalanuvchi) uchun vaqtinchalik xotira
final Map<int, double> _guestPartScrollPositions = {};
final Map<int, double> _guestPartAudioPositions = {};
final Map<int, int> _guestLastReadPartId = {};
final Map<int, int> _guestLastListenedPartId = {};

// Sessiya va foydalanuvchi holatini boshqarish (doimiy saqlash bilan)
class AuthSession extends ChangeNotifier {
  static const _kTokenKey = 'auth_token';
  static const _kUserKey = 'auth_user';

  String? _token;
  Map<String, dynamic>? _user;
  Map<String, dynamic>? _stats;

  String? get token => _token;
  Map<String, dynamic>? get user => _user;
  Map<String, dynamic>? get stats => _stats;

  bool get isLoggedIn => _token != null && _token!.isNotEmpty && _user != null;
  bool get isAdmin => isLoggedIn && (_user?['role'] == 'admin');
  bool get isPremium =>
      isAdmin ||
      (_user?['is_premium'] == true) ||
      (_stats?['is_premium'] == true);
  int get streakDays =>
      _asInt(_stats?['streak_days'] ?? _user?['streak_days'], 0);
  int? get userId => isLoggedIn ? _asInt(_user?['id']) : null;
  String get fullName => (_user?['full_name'] ?? 'Foydalanuvchi').toString();
  String get username => (_user?['username'] ?? '').toString();
  String get avatarUrl => (_user?['avatar_url'] ?? '').toString();

  Map<String, String> authHeaders({bool jsonContent = false}) {
    final headers = <String, String>{};
    if (jsonContent) {
      headers['Content-Type'] = 'application/json';
    }
    if (_token != null && _token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_token';
    }
    return headers;
  }

  Future<void> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedToken = prefs.getString(_kTokenKey);
      final savedUserRaw = prefs.getString(_kUserKey);
      if (savedToken != null && savedToken.isNotEmpty) {
        _token = savedToken;
        if (savedUserRaw != null && savedUserRaw.isNotEmpty) {
          _user = _asMap(jsonDecode(savedUserRaw));
        }
        notifyListeners();
        refreshMe();
      }
    } catch (_) {}
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_token != null && _token!.isNotEmpty) {
        await prefs.setString(_kTokenKey, _token!);
      }
      if (_user != null) {
        await prefs.setString(_kUserKey, jsonEncode(_user));
      }
    } catch (_) {}
  }

  Future<void> _clearPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kTokenKey);
      await prefs.remove(_kUserKey);
    } catch (_) {}
  }

  void setSession(String token, Map<String, dynamic> user) {
    _token = token;
    _user = user;
    _stats = null;
    _saveToPrefs();
    notifyListeners();
  }

  void updateUser(Map<String, dynamic> user) {
    _user = user;
    _saveToPrefs();
    notifyListeners();
  }

  void clearSession() {
    _token = null;
    _user = null;
    _stats = null;
    _clearPrefs();
    notifyListeners();
  }

  Future<bool> refreshMe() async {
    if (_token == null || _token!.isEmpty) return false;
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/auth/me'),
            headers: authHeaders(),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        if (data['user'] is Map) {
          _user = _asMap(data['user']);
          _saveToPrefs();
        }
        if (data['stats'] is Map) {
          _stats = _asMap(data['stats']);
        }
        notifyListeners();
        return true;
      } else if (res.statusCode == 401) {
        clearSession();
        return false;
      }
    } catch (_) {}
    return false;
  }

  Future<void> logout() async {
    final savedToken = _token;
    if (savedToken != null && savedToken.isNotEmpty) {
      try {
        await http.post(
          Uri.parse('$baseUrl/auth/logout'),
          headers: {'Authorization': 'Bearer $savedToken'},
        );
      } catch (_) {}
    }
    clearSession();
  }
}

final AuthSession authSession = AuthSession();

// Yordamchi funksiyalar
Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return {};
}

Map<String, dynamic> _decodeJson(http.Response res) {
  try {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return {};
}

String _errorDetail(http.Response res, String fallback) {
  final data = _decodeJson(res);
  final detail = data['detail'];
  if (detail != null && detail.toString().trim().isNotEmpty) {
    return detail.toString();
  }
  return fallback;
}

int _asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _asDouble(dynamic value, [double fallback = 0.0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

bool _isPartFree(Map<String, dynamic> part) {
  final v = part['is_free'];
  return v == 1 || v == true || v == '1';
}

bool _canAccessPart(Map<String, dynamic> part) {
  return _isPartFree(part) || authSession.isPremium;
}

bool _hasAudioUrl(Map<String, dynamic> part) {
  return (part['audio_url'] ?? '').toString().trim().isNotEmpty;
}

String _resolveMediaUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  return '$baseUrl${trimmed.startsWith('/') ? trimmed : '/$trimmed'}';
}

String _formatMinutes(int minutes) {
  if (minutes <= 0) return 'Ko‘rsatilmagan';
  final hours = minutes ~/ 60;
  final mins = minutes % 60;
  if (hours > 0) return '$hours soat $mins daq';
  return '$mins daq';
}

String _libraryStatusLabel(String? status) {
  switch (status) {
    case 'saved':
      return 'Saqlangan';
    case 'reading':
      return 'O‘qiyapman';
    case 'finished':
      return 'Tugatdim';
    default:
      return '';
  }
}

Color _libraryStatusColor(String? status) {
  switch (status) {
    case 'saved':
      return kBrandOrange;
    case 'reading':
      return Colors.amber;
    case 'finished':
      return Colors.green;
    default:
      return Colors.grey;
  }
}

String _initials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

Future<bool> _openAuthScreen(BuildContext context) async {
  final result = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => MutolaaAuthPage(
        baseUrl: baseUrl,
        onAuthenticated: (token, user) async {
          authSession.setSession(token, user);
          await authSession.refreshMe();
        },
      ),
    ),
  );
  return result == true;
}

Future<void> _openPremiumScreen(BuildContext context) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PremiumPage(
        baseUrl: baseUrl,
        isLoggedIn: () => authSession.isLoggedIn,
        authHeaders: authSession.authHeaders,
        onRequireAuth: _openAuthScreen,
        onRefreshMe: () async {
          await authSession.refreshMe();
        },
        onSessionExpired: authSession.clearSession,
      ),
    ),
  );
}

Future<void> _sendProgressToServer({
  required int bookId,
  required int partId,
  required String mode,
  double? scrollOffset,
  double? audioPositionSec,
  String? tokenSnapshot,
}) async {
  final token = tokenSnapshot ?? authSession.token;
  if (token == null || token.isEmpty) return;

  final payload = <String, dynamic>{
    'book_id': bookId,
    'part_id': partId,
    'mode': mode,
  };
  if (scrollOffset != null) {
    payload['scroll_offset'] = scrollOffset < 0 ? 0.0 : scrollOffset;
  }
  if (audioPositionSec != null) {
    payload['audio_position_sec'] = audioPositionSec < 0 ? 0.0 : audioPositionSec;
  }

  try {
    final res = await http.post(
      Uri.parse('$baseUrl/progress'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    );
    if (res.statusCode == 401 && token == authSession.token) {
      authSession.clearSession();
    }
  } catch (_) {}
}

// Mutolaaxona logosi vidjeti
Widget _buildAppLogo({double size = 34, double radius = 10}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.asset(
      'assets/logo.png',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [kBrandOrange, kBrandDeepOrange],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(Icons.menu_book_rounded,
            color: Colors.white, size: size * 0.58),
      ),
    ),
  );
}

// Hamma sahifada bir xil ishlaydigan kitob muqovasi vidjeti
Widget _buildBookCover(
  Map<String, dynamic> book, {
  double width = 54,
  double height = 76,
  double radius = 10,
  double iconSize = 28,
  IconData fallbackIcon = Icons.menu_book_rounded,
}) {
  final fullUrl = _resolveMediaUrl((book['cover_url'] ?? '').toString());

  Widget placeholder() => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [kBrandOrange, kBrandDeepOrange],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(fallbackIcon, color: Colors.white, size: iconSize),
      );

  if (fullUrl.isEmpty) return placeholder();

  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.network(
      fullUrl,
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => placeholder(),
    ),
  );
}

// Premium foydalanuvchilar uchun oltin ramkali Avatar vidjeti
Widget _buildUserAvatar({
  required String name,
  String avatarUrl = '',
  bool isPremium = false,
  double radius = 44,
  bool isGuest = false,
}) {
  final fullUrl = _resolveMediaUrl(avatarUrl);

  final Widget avatar = CircleAvatar(
    radius: radius,
    backgroundColor: isPremium
        ? const Color(0xFF2D210B)
        : kBrandOrange.withValues(alpha: 0.2),
    backgroundImage:
        (!isGuest && fullUrl.isNotEmpty) ? NetworkImage(fullUrl) : null,
    child: (isGuest || fullUrl.isEmpty)
        ? (isGuest
            ? Icon(Icons.person, size: radius)
            : Text(
                _initials(name),
                style: TextStyle(
                  fontSize: radius * 0.62,
                  fontWeight: FontWeight.bold,
                  color: isPremium ? const Color(0xFFFFD54F) : kBrandOrange,
                ),
              ))
        : null,
  );

  if (!isPremium) return avatar;

  return Container(
    padding: const EdgeInsets.all(3.5),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const LinearGradient(
        colors: [
          Color(0xFFFFE082),
          Color(0xFFFFB300),
          Color(0xFFFF6F00),
          Color(0xFFFFD54F),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.amber.withValues(alpha: 0.45),
          blurRadius: 14,
          spreadRadius: 1,
        ),
      ],
    ),
    child: avatar,
  );
}

// Fayl tanlab backend'ga rasm yuklash funksiyasi (Admin token bilan)
Future<String?> _pickAndUploadCover(
  void Function(String text, {bool isError}) showMsg,
) async {
  try {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      showMsg('Rasm faylini o‘qib bo‘lmadi.', isError: true);
      return null;
    }

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/admin/upload-cover'),
    );
    request.headers.addAll(authSession.authHeaders());
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: file.name.isNotEmpty ? file.name : 'cover.jpg',
      ),
    );
    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);
    final data = _decodeJson(res);
    if (res.statusCode == 200) {
      showMsg('Rasm muvaffaqiyatli yuklandi!');
      return (data['cover_url'] ?? '').toString();
    }
    if (res.statusCode == 401) authSession.clearSession();
    showMsg(
      _errorDetail(res, 'Rasm yuklashda xatolik: ${res.statusCode}'),
      isError: true,
    );
  } catch (e) {
    showMsg('Rasm yuklashda xatolik: $e', isError: true);
  }
  return null;
}

// Fayl tanlab backend'ga MP3 / audio yuklash funksiyasi (Admin token bilan)
Future<String?> _pickAndUploadAudio(
  void Function(String text, {bool isError}) showMsg,
) async {
  try {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'm4a', 'wav', 'ogg', 'aac'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      showMsg('Audio faylini o‘qib bo‘lmadi.', isError: true);
      return null;
    }

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/admin/upload-audio'),
    );
    request.headers.addAll(authSession.authHeaders());
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: file.name.isNotEmpty ? file.name : 'audio.mp3',
      ),
    );
    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);
    final data = _decodeJson(res);
    if (res.statusCode == 200) {
      showMsg('Audio muvaffaqiyatli yuklandi!');
      return (data['audio_url'] ?? '').toString();
    }
    if (res.statusCode == 401) authSession.clearSession();
    showMsg(
      _errorDetail(res, 'Audio yuklashda xatolik: ${res.statusCode}'),
      isError: true,
    );
  } catch (e) {
    showMsg('Audio yuklashda xatolik: $e', isError: true);
  }
  return null;
}

void _showLockedPartDialog(BuildContext context, String partTitle) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.workspace_premium, color: Colors.amber, size: 40),
      title: const Text('Premium qism'),
      content: Text(
        '"$partTitle" pullik qism. Barcha pullik qismlar, VIP turnirlar va VIP profilni ochish uchun Premium obunaga o‘ting.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Yopish'),
        ),
        FilledButton.icon(
          onPressed: () {
            Navigator.pop(ctx);
            _openPremiumScreen(context);
          },
          icon: const Icon(Icons.workspace_premium, size: 18),
          label: const Text('Premium olish'),
        ),
      ],
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'uz.mutolaaxona.app.audio',
      androidNotificationChannelName: 'Mutolaaxona Audio',
      androidNotificationOngoing: true,
    );
  }
  await authSession.restoreSession();
  bool isDark = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    isDark = prefs.getBool('is_dark_mode') ?? true;
  } catch (_) {}
  runApp(MutolaaApp(initialDarkMode: isDark));
}

class MutolaaApp extends StatefulWidget {
  final bool initialDarkMode;

  const MutolaaApp({super.key, required this.initialDarkMode});

  @override
  State<MutolaaApp> createState() => _MutolaaAppState();
}

class _MutolaaAppState extends State<MutolaaApp> {
  late ThemeMode _themeMode;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialDarkMode ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> _toggleTheme() async {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('is_dark_mode', _themeMode == ThemeMode.dark);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mutolaaxona',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: kBrandOrange,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        cardTheme: CardThemeData(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: kBrandOrange,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        cardTheme: CardThemeData(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      home: MainNavigation(
        isDarkMode: _themeMode == ThemeMode.dark,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

class MainNavigation extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  const MainNavigation({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;

  void _goToTab(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      MutolaaHomePage(
        baseUrl: baseUrl,
        isDarkMode: widget.isDarkMode,
        onToggleTheme: widget.onToggleTheme,
        onOpenTournament: () => _goToTab(2),
        authListenable: authSession,
        isLoggedIn: () => authSession.isLoggedIn,
        isPremium: () => authSession.isPremium,
        fullName: () => authSession.fullName,
        streakDays: () => authSession.streakDays,
        currentUserId: () => authSession.userId,
        authHeaders: authSession.authHeaders,
        onOpenBook: (ctx, book) async {
          await Navigator.push(
            ctx,
            MaterialPageRoute(builder: (_) => BookDetailPage(book: book)),
          );
        },
      ),
      const CategoriesPage(),
      ProTournamentPage(
        baseUrl: baseUrl,
        isLoggedIn: () => authSession.isLoggedIn,
        isPremium: () => authSession.isPremium,
        isAdmin: () => authSession.isAdmin,
        currentUserId: () => authSession.userId,
        authHeaders: authSession.authHeaders,
        onRequireAuth: _openAuthScreen,
        onOpenPremium: _openPremiumScreen,
        onRefreshMe: () async {
          await authSession.refreshMe();
        },
        onSessionExpired: authSession.clearSession,
      ),
      const LibraryPage(),
      ProfilePage(
        isDarkMode: widget.isDarkMode,
        onToggleTheme: widget.onToggleTheme,
      ),
    ];

    return Scaffold(
      body: pages[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _goToTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Asosiy'),
          NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view),
              label: 'Toifalar'),
          NavigationDestination(
              icon: Icon(Icons.emoji_events_outlined),
              selectedIcon: Icon(Icons.emoji_events),
              label: 'Turnir'),
          NavigationDestination(
              icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books),
              label: 'Javon'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profil'),
        ],
      ),
    );
  }
}

// --- KIRISH VA RO'YXATDAN O'TISH SAHIFASI ---
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _loginUsernameCtrl = TextEditingController();
  final _loginPasswordCtrl = TextEditingController();
  bool _hideLoginPwd = true;
  bool _loginLoading = false;
  String _loginError = '';

  final _regFullNameCtrl = TextEditingController();
  final _regUsernameCtrl = TextEditingController();
  final _regPasswordCtrl = TextEditingController();
  bool _hideRegPwd = true;
  bool _regLoading = false;
  String _regError = '';

  @override
  void dispose() {
    _loginUsernameCtrl.dispose();
    _loginPasswordCtrl.dispose();
    _regFullNameCtrl.dispose();
    _regUsernameCtrl.dispose();
    _regPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    final username = _loginUsernameCtrl.text.trim();
    final password = _loginPasswordCtrl.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _loginError = 'Username va parolni kiriting.');
      return;
    }

    setState(() {
      _loginLoading = true;
      _loginError = '';
    });
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': username,
          'password': password,
        }),
      );
      final data = _decodeJson(res);
      if (res.statusCode == 200) {
        final token = (data['token'] ?? '').toString();
        final user = _asMap(data['user']);
        authSession.setSession(token, user);
        await authSession.refreshMe();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text('Xush kelibsiz, ${user['full_name'] ?? username}!'),
          ),
        );
        Navigator.pop(context, true);
        return;
      }
      if (mounted) {
        setState(() {
          _loginError = _errorDetail(res, 'Kirishda xatolik: ${res.statusCode}');
          _loginLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loginError =
              'Serverga ulanib bo‘lmadi. main.py ishlayotganini tekshiring.';
          _loginLoading = false;
        });
      }
    }
  }

  Future<void> _submitRegister() async {
    final fullName = _regFullNameCtrl.text.trim();
    final username = _regUsernameCtrl.text.trim().toLowerCase();
    final password = _regPasswordCtrl.text;

    if (fullName.length < 2) {
      setState(() => _regError = 'Ism kamida 2 ta harf bo‘lishi kerak.');
      return;
    }
    if (!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(username)) {
      setState(() => _regError =
          'Username 3–32 ta lotin harfi, raqam yoki "_" dan iborat bo‘lsin.');
      return;
    }
    if (password.length < 6) {
      setState(() => _regError = 'Parol kamida 6 ta belgidan iborat bo‘lsin.');
      return;
    }

    setState(() {
      _regLoading = true;
      _regError = '';
    });
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': username,
          'full_name': fullName,
          'password': password,
        }),
      );
      final data = _decodeJson(res);
      if (res.statusCode == 200) {
        final token = (data['token'] ?? '').toString();
        final user = _asMap(data['user']);
        authSession.setSession(token, user);
        await authSession.refreshMe();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Muvaffaqiyatli ro‘yxatdan o‘tdingiz!'),
          ),
        );
        Navigator.pop(context, true);
        return;
      }
      if (mounted) {
        setState(() {
          _regError = _errorDetail(
              res, 'Ro‘yxatdan o‘tishda xatolik: ${res.statusCode}');
          _regLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _regError =
              'Serverga ulanib bo‘lmadi. main.py ishlayotganini tekshiring.';
          _regLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Akkaunt'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.login), text: 'Kirish'),
              Tab(icon: Icon(Icons.person_add), text: 'Ro‘yxatdan o‘tish'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 10),
                Center(child: _buildAppLogo(size: 74, radius: 18)),
                const SizedBox(height: 12),
                const Text(
                  'Mutolaaxona',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _loginUsernameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.alternate_email),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _loginPasswordCtrl,
                  obscureText: _hideLoginPwd,
                  onSubmitted: (_) => _loginLoading ? null : _submitLogin(),
                  decoration: InputDecoration(
                    labelText: 'Parol',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(_hideLoginPwd
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _hideLoginPwd = !_hideLoginPwd),
                    ),
                  ),
                ),
                if (_loginError.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_loginError,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _loginLoading ? null : _submitLogin,
                  icon: _loginLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: Text(_loginLoading ? 'Tekshirilmoqda...' : 'Kirish'),
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Test akkauntlar:\n• Admin: elchinbek_admin / admin123\n• Foydalanuvchi: ali_99 / 123456',
                      style:
                          TextStyle(color: Colors.grey.shade500, fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
            ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 10),
                Center(child: _buildAppLogo(size: 62, radius: 16)),
                const SizedBox(height: 10),
                const Text(
                  'Yangi akkaunt yaratish',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _regFullNameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Ism va familiya',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regUsernameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Username (masalan: jasur_01)',
                    prefixIcon: Icon(Icons.alternate_email),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regPasswordCtrl,
                  obscureText: _hideRegPwd,
                  onSubmitted: (_) => _regLoading ? null : _submitRegister(),
                  decoration: InputDecoration(
                    labelText: 'Parol (kamida 6 ta belgi)',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(_hideRegPwd
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _hideRegPwd = !_hideRegPwd),
                    ),
                  ),
                ),
                if (_regError.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_regError,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _regLoading ? null : _submitRegister,
                  icon: _regLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.person_add),
                  label: Text(
                      _regLoading ? 'Yaratilmoqda...' : 'Ro‘yxatdan o‘tish'),
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// 1. ASOSIY SAHIFA
class HomePage extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenTournament;

  const HomePage({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.onOpenTournament,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<dynamic> _books = [];
  List<dynamic> _filteredBooks = [];
  bool _isLoading = true;
  String _error = '';
  int? _lastAuthUserId;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _lastAuthUserId = authSession.userId;
    authSession.addListener(_onAuthChanged);
    _fetchBooks();
  }

  @override
  void dispose() {
    authSession.removeListener(_onAuthChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (_lastAuthUserId != authSession.userId) {
      _lastAuthUserId = authSession.userId;
      _fetchBooks();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _fetchBooks() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = '';
      });
    }
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/books'),
        headers: authSession.authHeaders(),
      );
      if (response.statusCode == 200) {
        final data = _decodeJson(response);
        final list = List<dynamic>.from(data['books'] ?? []);
        if (!mounted) return;
        setState(() {
          _books = list;
          _applySearch(_searchController.text);
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _error = 'Xatolik: ${response.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            'Backend serverga ulanib bo‘lmadi.\nmain.py ishlayotganini tekshiring.';
        _isLoading = false;
      });
    }
  }

  void _applySearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      _filteredBooks = List<dynamic>.from(_books);
    } else {
      _filteredBooks = _books.where((item) {
        final book = _asMap(item);
        final title = (book['title'] ?? '').toString().toLowerCase();
        final author = (book['author'] ?? '').toString().toLowerCase();
        final cat = (book['category'] ?? '').toString().toLowerCase();
        return title.contains(q) || author.contains(q) || cat.contains(q);
      }).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final streak = authSession.streakDays;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            _buildAppLogo(size: 32, radius: 9),
            const SizedBox(width: 10),
            const Text('Mutolaaxona',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (authSession.isLoggedIn && streak > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Chip(
                  avatar: const Icon(Icons.local_fire_department,
                      color: Colors.deepOrange, size: 16),
                  label: Text('$streak',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          IconButton(
            tooltip: widget.isDarkMode ? 'Kunduzgi rejim' : 'Tungi rejim',
            icon: Icon(
                widget.isDarkMode ? Icons.light_mode : Icons.dark_mode_outlined),
            onPressed: widget.onToggleTheme,
          ),
          IconButton(
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
            onPressed: _fetchBooks,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(_error,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _applySearch(val)),
                      decoration: InputDecoration(
                        hintText: 'Kitob yoki muallif qidirish...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _applySearch(''));
                                },
                              )
                            : null,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    InkWell(
                      onTap: widget.onOpenTournament,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [kBrandDeepOrange, kBrandOrange],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pro Kitobxonlar Turniri',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Musobaqalarda qatnashing, shohsupaga chiqing va sovrinlar yutib oling!',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: 12),
                            Icon(Icons.emoji_events,
                                color: Colors.white, size: 46),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Barcha kitoblar',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${_filteredBooks.length} ta',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_filteredBooks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text('Qidiruv bo‘yicha kitob topilmadi.'),
                        ),
                      )
                    else
                      ..._filteredBooks.map((item) {
                        final book = _asMap(item);
                        final partsCount = _asInt(book['parts_count']);
                        final avgRating = _asDouble(book['avg_rating']);
                        final reviewsCount = _asInt(book['reviews_count']);
                        final libStatus = book['library_status']?.toString();
                        final libLabel = _libraryStatusLabel(libStatus);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      BookDetailPage(book: book),
                                ),
                              ).then((_) => _fetchBooks());
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  _buildBookCover(book),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          book['title'] ?? 'Nomsiz kitob',
                                          style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          book['author'] ??
                                              'Muallif ko‘rsatilmagan',
                                          style: TextStyle(
                                              color: Colors.grey.shade500),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            Chip(
                                              label: Text(
                                                book['category'] ?? 'Umumiy',
                                                style: const TextStyle(
                                                    fontSize: 11),
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                            ),
                                            if (partsCount > 0)
                                              Chip(
                                                label: Text(
                                                  '$partsCount qism',
                                                  style: const TextStyle(
                                                      fontSize: 11),
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                              ),
                                            if (reviewsCount > 0)
                                              Chip(
                                                avatar: const Icon(
                                                    Icons.star_rounded,
                                                    color: Colors.amber,
                                                    size: 14),
                                                label: Text(
                                                  '${avgRating.toStringAsFixed(1)} ($reviewsCount)',
                                                  style: const TextStyle(
                                                      fontSize: 11),
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                              ),
                                            if (libLabel.isNotEmpty)
                                              Chip(
                                                label: Text(
                                                  libLabel,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: _libraryStatusColor(
                                                        libStatus),
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.arrow_forward_ios, size: 16),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
    );
  }
}

// KITOB ICHIGA KIRISH EKRANI (Mutolaaxona uslubidagi tugmalar bilan)
class BookDetailPage extends StatefulWidget {
  final Map<String, dynamic> book;

  const BookDetailPage({super.key, required this.book});

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late Map<String, dynamic> _book;
  List<dynamic> _parts = [];
  Map<String, dynamic> _progressParts = {};
  int? _lastReadPartId;
  int? _lastListenedPartId;
  int _totalDurationMin = 0;
  String? _libraryStatus;
  bool _isLoadingParts = true;
  bool _updatingLibrary = false;

  @override
  void initState() {
    super.initState();
    _book = Map<String, dynamic>.from(widget.book);
    _libraryStatus = _book['library_status']?.toString();
    _loadAll();
  }

  Future<void> _loadAll() async {
    if (mounted) setState(() => _isLoadingParts = true);
    final bookId = _asInt(_book['id']);

    try {
      final bookRes = await http.get(
        Uri.parse('$baseUrl/books/$bookId'),
        headers: authSession.authHeaders(),
      );
      if (bookRes.statusCode == 200) {
        final bData = _decodeJson(bookRes);
        if (bData.isNotEmpty) {
          _book = bData;
          _libraryStatus = bData['library_status']?.toString();
        }
      }
    } catch (_) {}

    try {
      final partsRes = await http.get(Uri.parse('$baseUrl/books/$bookId/parts'));
      if (partsRes.statusCode == 200) {
        final data = _decodeJson(partsRes);
        _parts = List<dynamic>.from(data['parts'] ?? []);
        _totalDurationMin = _asInt(data['total_duration_min']);
      }
    } catch (_) {}

    if (authSession.isLoggedIn) {
      try {
        final progRes = await http.get(
          Uri.parse('$baseUrl/progress/$bookId'),
          headers: authSession.authHeaders(),
        );
        if (progRes.statusCode == 200) {
          final pData = _decodeJson(progRes);
          _lastReadPartId = pData['last_read_part_id'] == null
              ? null
              : _asInt(pData['last_read_part_id']);
          _lastListenedPartId = pData['last_listened_part_id'] == null
              ? null
              : _asInt(pData['last_listened_part_id']);
          _progressParts = _asMap(pData['parts']);
        } else if (progRes.statusCode == 401) {
          authSession.clearSession();
        }
      } catch (_) {}
    } else {
      _lastReadPartId = _guestLastReadPartId[bookId];
      _lastListenedPartId = _guestLastListenedPartId[bookId];
      _progressParts = {};
    }

    if (mounted) setState(() => _isLoadingParts = false);
  }

  Future<void> _setLibraryStatus(String status) async {
    if (!authSession.isLoggedIn) {
      final loggedIn = await _openAuthScreen(context);
      if (!loggedIn) return;
      await _loadAll();
    }

    final bookId = _asInt(_book['id']);
    setState(() => _updatingLibrary = true);
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/library/$bookId'),
        headers: authSession.authHeaders(jsonContent: true),
        body: jsonEncode({'status': status}),
      );
      if (res.statusCode == 200) {
        if (!mounted) return;
        setState(() => _libraryStatus = status);
        await authSession.refreshMe();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text('Javon: ${_libraryStatusLabel(status)}'),
          ),
        );
      } else if (res.statusCode == 401) {
        authSession.clearSession();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Sessiya tugagan, qayta tizimga kiring.')),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_errorDetail(res, 'Javonni yangilab bo‘lmadi.')),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Server bilan aloqa xatosi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingLibrary = false);
    }
  }

  Future<void> _removeFromLibrary() async {
    if (!authSession.isLoggedIn) return;
    final bookId = _asInt(_book['id']);
    setState(() => _updatingLibrary = true);
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/library/$bookId'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        if (!mounted) return;
        setState(() => _libraryStatus = null);
        await authSession.refreshMe();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kitob javondan olib tashlandi.')),
        );
      } else if (res.statusCode == 401) {
        authSession.clearSession();
      }
    } catch (_) {}
    if (mounted) setState(() => _updatingLibrary = false);
  }

  int _findStartIndex({required bool forAudio}) {
    final savedPartId = forAudio ? _lastListenedPartId : _lastReadPartId;
    if (savedPartId != null) {
      final idx =
          _parts.indexWhere((p) => _asInt(_asMap(p)['id']) == savedPartId);
      if (idx >= 0 && _canAccessPart(_asMap(_parts[idx]))) return idx;
    }
    if (forAudio) {
      final firstWithAudio = _parts.indexWhere((p) {
        final m = _asMap(p);
        return _canAccessPart(m) && _hasAudioUrl(m);
      });
      if (firstWithAudio >= 0) return firstWithAudio;
    }
    final firstOpen = _parts.indexWhere((p) => _canAccessPart(_asMap(p)));
    return firstOpen >= 0 ? firstOpen : 0;
  }

  void _openReader(int index) {
    if (_parts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Hozircha qismlar yo‘q. Admin panel → Qism bo‘limidan qo‘shing.')),
      );
      return;
    }
    final part = _asMap(_parts[index]);
    if (!_canAccessPart(part)) {
      _showLockedPartDialog(context, part['title']?.toString() ?? 'Qism');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BookReaderPage(
          book: _book,
          parts: _parts,
          initialIndex: index,
          initialProgress: Map<String, dynamic>.from(_progressParts),
        ),
      ),
    ).then((_) {
      authSession.refreshMe();
      _loadAll();
    });
  }

  void _openAudio(int index) {
    if (_parts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Hozircha qismlar yo‘q. Admin panel → Qism bo‘limidan qo‘shing.')),
      );
      return;
    }
    final part = _asMap(_parts[index]);
    if (!_canAccessPart(part)) {
      _showLockedPartDialog(context, part['title']?.toString() ?? 'Qism');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AudioPlayerPage(
          book: _book,
          parts: _parts,
          initialIndex: index,
          initialProgress: Map<String, dynamic>.from(_progressParts),
        ),
      ),
    ).then((_) {
      authSession.refreshMe();
      _loadAll();
    });
  }

  void _openQuiz() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BookQuizPage(
          baseUrl: baseUrl,
          bookId: _asInt(_book['id']),
          bookTitle: (_book['title'] ?? 'Kitob').toString(),
          isLoggedIn: () => authSession.isLoggedIn,
          authHeaders: authSession.authHeaders,
          onRequireAuth: _openAuthScreen,
          onRefreshMe: () async {
            await authSession.refreshMe();
          },
          onSessionExpired: authSession.clearSession,
        ),
      ),
    ).then((_) => _loadAll());
  }

  void _openReviews() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BookReviewsPage(
          baseUrl: baseUrl,
          bookId: _asInt(_book['id']),
          bookTitle: (_book['title'] ?? 'Kitob').toString(),
          isLoggedIn: () => authSession.isLoggedIn,
          isAdmin: () => authSession.isAdmin,
          authHeaders: authSession.authHeaders,
          onRequireAuth: _openAuthScreen,
          onSessionExpired: authSession.clearSession,
        ),
      ),
    ).then((_) => _loadAll());
  }

  @override
  Widget build(BuildContext context) {
    final title = _book['title'] ?? 'Nomsiz kitob';
    final author = _book['author'] ?? 'Muallif ko‘rsatilmagan';
    final category = _book['category'] ?? 'Umumiy';
    final description = (_book['description'] ?? '').toString().trim();
    final durationMin =
        _totalDurationMin > 0 ? _totalDurationMin : _asInt(_book['duration_min']);
    final avgRating = _asDouble(_book['avg_rating']);
    final reviewsCount = _asInt(_book['reviews_count']);
    final quizCount = _asInt(_book['quiz_count']);

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: _libraryStatus == null
                ? 'Javonga saqlash'
                : 'Javondan olib tashlash',
            icon: Icon(
              _libraryStatus != null ? Icons.bookmark : Icons.bookmark_border,
              color: _libraryStatus != null
                  ? _libraryStatusColor(_libraryStatus)
                  : null,
            ),
            onPressed: _updatingLibrary
                ? null
                : () {
                    if (_libraryStatus == null) {
                      _setLibraryStatus('saved');
                    } else {
                      _removeFromLibrary();
                    }
                  },
          ),
          IconButton(
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
            onPressed: _loadAll,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: _buildBookCover(
                _book,
                width: 155,
                height: 215,
                radius: 16,
                iconSize: 72,
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(author,
                  style: TextStyle(fontSize: 16, color: Colors.grey.shade500)),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                    avatar: const Icon(Icons.category_outlined, size: 18),
                    label: Text(category)),
                Chip(
                    avatar: const Icon(Icons.access_time, size: 18),
                    label: Text(_formatMinutes(durationMin))),
                if (!_isLoadingParts)
                  Chip(
                      avatar: const Icon(Icons.layers_outlined, size: 18),
                      label: Text('${_parts.length} qism')),
                ActionChip(
                  avatar: const Icon(Icons.star_rounded,
                      color: Colors.amber, size: 18),
                  label: Text(reviewsCount > 0
                      ? '${avgRating.toStringAsFixed(1)} ($reviewsCount)'
                      : 'Baholash'),
                  onPressed: _openReviews,
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF9B54), kBrandDeepOrange],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: kBrandOrange.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () =>
                            _openReader(_findStartIndex(forAudio: false)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.menu_book_rounded,
                                  color: Colors.white, size: 22),
                              const SizedBox(width: 8),
                              Text(
                                _lastReadPartId != null
                                    ? 'Davom etish'
                                    : 'O‘qish',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: kBrandOrange.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: kBrandOrange.withValues(alpha: 0.55),
                        width: 1.4,
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () =>
                            _openAudio(_findStartIndex(forAudio: true)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.headphones_rounded,
                                  color: kBrandOrange, size: 22),
                              const SizedBox(width: 8),
                              Text(
                                _lastListenedPartId != null
                                    ? 'Audio davom'
                                    : 'Audio',
                                style: const TextStyle(
                                  color: kBrandOrange,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.bold,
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Card(
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: kBrandOrange.withValues(alpha: 0.25),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _openQuiz,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: kBrandOrange.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.quiz_rounded,
                                  color: kBrandOrange, size: 18),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                quizCount > 0
                                    ? 'Test ($quizCount)'
                                    : 'Kitob testi',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Card(
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: kBrandOrange.withValues(alpha: 0.25),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _openReviews,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.star_rounded,
                                  color: Colors.amber, size: 18),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Izohlar ($reviewsCount)',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Mening javonim',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (_libraryStatus != null)
                          TextButton(
                            onPressed:
                                _updatingLibrary ? null : _removeFromLibrary,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.red,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('Olib tashlash'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          avatar: const Icon(Icons.bookmark_outline, size: 16),
                          label: const Text('Saqlangan'),
                          selected: _libraryStatus == 'saved',
                          onSelected: _updatingLibrary
                              ? null
                              : (_) => _setLibraryStatus('saved'),
                        ),
                        ChoiceChip(
                          avatar: const Icon(Icons.auto_stories, size: 16),
                          label: const Text('O‘qiyapman'),
                          selected: _libraryStatus == 'reading',
                          onSelected: _updatingLibrary
                              ? null
                              : (_) => _setLibraryStatus('reading'),
                        ),
                        ChoiceChip(
                          avatar: const Icon(Icons.check_circle_outline,
                              size: 16),
                          label: const Text('Tugatdim'),
                          selected: _libraryStatus == 'finished',
                          onSelected: _updatingLibrary
                              ? null
                              : (_) => _setLibraryStatus('finished'),
                        ),
                      ],
                    ),
                    if (!authSession.isLoggedIn) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Javon va progress saqlanishi uchun tizimga kiring.',
                        style:
                            TextStyle(fontSize: 12, color: Colors.grey.shade500),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            const Text('Kitob haqida',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              description.isNotEmpty
                  ? description
                  : 'Bu kitob haqida tavsif hozircha qo‘shilmagan.',
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
            const SizedBox(height: 26),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Qismlar (boblar)',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text('${_parts.length} ta',
                    style: TextStyle(color: Colors.grey.shade500)),
              ],
            ),
            const SizedBox(height: 10),
            if (_isLoadingParts)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_parts.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Bu kitobga hali qismlar qo‘shilmagan.',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              ...List.generate(_parts.length, (index) {
                final part = _asMap(_parts[index]);
                final partId = _asInt(part['id']);
                final pNum = _asInt(part['part_number'], index + 1);
                final pTitle = part['title']?.toString() ?? '$pNum-qism';
                final pDur = _asInt(part['duration_min']);
                final isFree = _isPartFree(part);
                final canOpen = _canAccessPart(part);
                final hasAudio = _hasAudioUrl(part);
                final isLast = partId == _lastReadPartId ||
                    partId == _lastListenedPartId;

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: canOpen
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Colors.amber.withValues(alpha: 0.25),
                      child: canOpen
                          ? Text(
                              '$pNum',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            )
                          : const Icon(Icons.lock,
                              color: Colors.amber, size: 18),
                    ),
                    title: Text(
                      pTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (pDur > 0) Text('$pDur daq'),
                        Text(
                          isFree
                              ? 'Bepul'
                              : (authSession.isPremium
                                  ? 'Premium (Ochiq)'
                                  : 'Pullik'),
                          style: TextStyle(
                            color: canOpen ? Colors.green : Colors.amber,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                        if (hasAudio)
                          const Text(
                            '• MP3',
                            style: TextStyle(
                              color: kBrandOrange,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        if (isLast)
                          const Text(
                            '• Oxirgi',
                            style: TextStyle(color: kBrandOrange, fontSize: 12),
                          ),
                      ],
                    ),
                    onTap: () => _openReader(index),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'O‘qish',
                          icon: const Icon(Icons.menu_book_outlined, size: 20),
                          onPressed: () => _openReader(index),
                        ),
                        IconButton(
                          tooltip: hasAudio ? 'MP3 tinglash' : 'Audio (demo)',
                          icon: Icon(
                            Icons.headphones_outlined,
                            size: 20,
                            color: hasAudio ? kBrandOrange : null,
                          ),
                          onPressed: () => _openAudio(index),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// 2. TOIFALAR SAHIFASI
class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final categories = [
      {'name': 'Badiiy', 'icon': Icons.auto_stories, 'color': kBrandOrange},
      {'name': 'Bolalar', 'icon': Icons.child_care, 'color': Colors.amber},
      {
        'name': 'Shaxsiy rivojlanish',
        'icon': Icons.trending_up,
        'color': Colors.green
      },
      {'name': 'Tarix', 'icon': Icons.account_balance, 'color': Colors.brown},
      {'name': 'Biznes', 'icon': Icons.business_center, 'color': Colors.indigo},
      {'name': 'Ilmiy', 'icon': Icons.science, 'color': Colors.teal},
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Toifalar')),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.35,
        ),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final cat = categories[index];
          final name = cat['name'] as String;
          final icon = cat['icon'] as IconData;
          final color = cat['color'] as Color;
          return Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => CategoryBooksPage(category: name),
                  ),
                );
              },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 36, color: color),
                  const SizedBox(height: 8),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class CategoryBooksPage extends StatefulWidget {
  final String category;

  const CategoryBooksPage({super.key, required this.category});

  @override
  State<CategoryBooksPage> createState() => _CategoryBooksPageState();
}

class _CategoryBooksPageState extends State<CategoryBooksPage> {
  List<dynamic> _books = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uri = Uri.parse(
          '$baseUrl/books?category=${Uri.encodeComponent(widget.category)}');
      final res = await http.get(uri, headers: authSession.authHeaders());
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        _books = List<dynamic>.from(data['books'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.category)),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _books.isEmpty
              ? const Center(child: Text('Bu toifada hozircha kitob yo‘q.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _books.length,
                  itemBuilder: (context, index) {
                    final book = _asMap(_books[index]);
                    final partsCount = _asInt(book['parts_count']);
                    final libLabel =
                        _libraryStatusLabel(book['library_status']?.toString());
                    return Card(
                      child: ListTile(
                        leading: _buildBookCover(
                          book,
                          width: 40,
                          height: 56,
                          radius: 8,
                          iconSize: 20,
                        ),
                        title: Text(book['title'] ?? ''),
                        subtitle: Text(
                            '${book['author'] ?? ''}${partsCount > 0 ? ' • $partsCount qism' : ''}${libLabel.isNotEmpty ? ' • $libLabel' : ''}'),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => BookDetailPage(book: book),
                            ),
                          ).then((_) => _load());
                        },
                      ),
                    );
                  },
                ),
    );
  }
}

// 4. MENING JAVONIM SAHIFASI
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  List<dynamic> _books = [];
  Map<String, dynamic> _counts = {
    'all': 0,
    'saved': 0,
    'reading': 0,
    'finished': 0,
  };
  String _selectedStatus = 'all';
  bool _isLoading = false;
  int? _lastAuthUserId;

  @override
  void initState() {
    super.initState();
    _lastAuthUserId = authSession.userId;
    authSession.addListener(_onAuthChanged);
    if (authSession.isLoggedIn) {
      _fetchLibrary();
    }
  }

  @override
  void dispose() {
    authSession.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (_lastAuthUserId != authSession.userId) {
      _lastAuthUserId = authSession.userId;
      if (authSession.isLoggedIn) {
        _fetchLibrary();
      } else if (mounted) {
        setState(() {
          _books = [];
          _counts = {'all': 0, 'saved': 0, 'reading': 0, 'finished': 0};
        });
      }
    }
  }

  Future<void> _fetchLibrary() async {
    if (!authSession.isLoggedIn) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final query = _selectedStatus == 'all' ? '' : '?status=$_selectedStatus';
      final res = await http.get(
        Uri.parse('$baseUrl/library$query'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        if (!mounted) return;
        setState(() {
          _books = List<dynamic>.from(data['books'] ?? []);
          _counts = _asMap(data['counts']);
          _isLoading = false;
        });
        return;
      } else if (res.statusCode == 401) {
        authSession.clearSession();
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _changeStatus(int bookId, String action) async {
    try {
      http.Response res;
      if (action == 'remove') {
        res = await http.delete(
          Uri.parse('$baseUrl/library/$bookId'),
          headers: authSession.authHeaders(),
        );
      } else {
        res = await http.post(
          Uri.parse('$baseUrl/library/$bookId'),
          headers: authSession.authHeaders(jsonContent: true),
          body: jsonEncode({'status': action}),
        );
      }
      if (res.statusCode == 200) {
        await authSession.refreshMe();
        await _fetchLibrary();
      } else if (res.statusCode == 401) {
        authSession.clearSession();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!authSession.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mening javonim')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.library_books_outlined,
                    size: 72, color: kBrandOrange),
                const SizedBox(height: 16),
                const Text(
                  'Javoningizdan foydalanish uchun tizimga kiring',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Saqlangan kitoblar, o‘qilayotgan qism va MP3 audio to‘xtagan joyingiz akkauntingizda doimiy saqlanadi.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade500),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => _openAuthScreen(context),
                  icon: const Icon(Icons.login),
                  label: const Text('Kirish / Ro‘yxatdan o‘tish'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final filters = [
      {'key': 'all', 'label': 'Barchasi (${_asInt(_counts['all'])})'},
      {'key': 'reading', 'label': 'O‘qiyapman (${_asInt(_counts['reading'])})'},
      {'key': 'saved', 'label': 'Saqlangan (${_asInt(_counts['saved'])})'},
      {'key': 'finished', 'label': 'Tugatdim (${_asInt(_counts['finished'])})'},
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mening javonim'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchLibrary),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: filters.map((f) {
                final key = f['key'] as String;
                final label = f['label'] as String;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _selectedStatus == key,
                    onSelected: (_) {
                      setState(() => _selectedStatus = key);
                      _fetchLibrary();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _books.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Bu bo‘limda hozircha kitob yo‘q.\nIstalgan kitobga kirib "Saqlangan", "O‘qiyapman" yoki "Tugatdim" deb belgilashingiz mumkin.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _books.length,
                        itemBuilder: (context, index) {
                          final book = _asMap(_books[index]);
                          final bookId = _asInt(book['id']);
                          final status = book['status']?.toString();
                          final lastReadTitle =
                              (book['last_read_part_title'] ?? '').toString();
                          final lastAudioTitle =
                              (book['last_listened_part_title'] ?? '').toString();

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              leading: _buildBookCover(
                                book,
                                width: 44,
                                height: 62,
                                radius: 8,
                                iconSize: 22,
                              ),
                              title: Text(
                                book['title'] ?? '',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(book['author'] ?? ''),
                                  const SizedBox(height: 4),
                                  Text(
                                    _libraryStatusLabel(status),
                                    style: TextStyle(
                                      color: _libraryStatusColor(status),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                  if (lastReadTitle.isNotEmpty)
                                    Text(
                                      'O‘qilgan: $lastReadTitle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  if (lastAudioTitle.isNotEmpty)
                                    Text(
                                      'Audio: $lastAudioTitle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                ],
                              ),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        BookDetailPage(book: book),
                                  ),
                                ).then((_) => _fetchLibrary());
                              },
                              trailing: PopupMenuButton<String>(
                                onSelected: (action) =>
                                    _changeStatus(bookId, action),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                      value: 'saved', child: Text('Saqlangan')),
                                  PopupMenuItem(
                                      value: 'reading',
                                      child: Text('O‘qiyapman')),
                                  PopupMenuItem(
                                      value: 'finished',
                                      child: Text('Tugatdim')),
                                  PopupMenuDivider(),
                                  PopupMenuItem(
                                    value: 'remove',
                                    child: Text('Javondan olib tashlash',
                                        style: TextStyle(color: Colors.red)),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

// --- PROFIL UCHUN ISMNI TAHRIRLASH OYNASI ---
class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog();

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _ctrl;
  bool _busy = false;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: authSession.fullName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final newName = _ctrl.text.trim();
    if (newName.length < 2) {
      setState(() => _err = 'Ism kamida 2 ta harf bo‘lishi kerak.');
      return;
    }

    setState(() {
      _busy = true;
      _err = '';
    });

    try {
      final res = await http
          .patch(
            Uri.parse('$baseUrl/auth/me'),
            headers: authSession.authHeaders(jsonContent: true),
            body: jsonEncode({'full_name': newName}),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        if (data['user'] is Map) {
          authSession.updateUser(_asMap(data['user']));
        }
        Navigator.pop(context, 'updated');
        return;
      }
      if (res.statusCode == 401) {
        authSession.clearSession();
        Navigator.pop(context, 'expired');
        return;
      }
      setState(() {
        _busy = false;
        _err = _errorDetail(res, 'Saqlashda xatolik: ${res.statusCode}');
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err =
            'Server javob bermadi (vaqt tugadi). main.py ishlayotganini tekshiring.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = 'Server bilan aloqa xatosi: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ismni tahrirlash'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              enabled: !_busy,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _save(),
              decoration: const InputDecoration(
                labelText: 'Ism va familiya',
                border: OutlineInputBorder(),
              ),
            ),
            if (_err.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _err,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Bekor qilish'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check, size: 18),
          label: Text(_busy ? 'Saqlanmoqda...' : 'Saqlash'),
        ),
      ],
    );
  }
}

// --- PROFIL UCHUN PAROLNI O'ZGARTIRISH OYNASI ---
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _oldCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _busy = false;
  String _err = '';

  @override
  void dispose() {
    _oldCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_oldCtrl.text.isEmpty) {
      setState(() => _err = 'Eski parolni kiriting.');
      return;
    }
    if (_newCtrl.text.length < 6) {
      setState(() => _err = 'Yangi parol kamida 6 belgi bo‘lsin.');
      return;
    }
    if (_newCtrl.text != _confirmCtrl.text) {
      setState(() => _err = 'Parollar mos emas.');
      return;
    }

    setState(() {
      _busy = true;
      _err = '';
    });

    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/auth/change-password'),
            headers: authSession.authHeaders(jsonContent: true),
            body: jsonEncode({
              'old_password': _oldCtrl.text,
              'new_password': _newCtrl.text,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, 'updated');
        return;
      }
      if (res.statusCode == 401) {
        authSession.clearSession();
        Navigator.pop(context, 'expired');
        return;
      }
      setState(() {
        _busy = false;
        _err = _errorDetail(res, 'Parolni o‘zgartirib bo‘lmadi.');
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = 'Server javob bermadi (vaqt tugadi).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = 'Server bilan aloqa xatosi: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Parolni o‘zgartirish'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _oldCtrl,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Eski parol',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _newCtrl,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Yangi parol (min 6 belgi)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirmCtrl,
              obscureText: true,
              enabled: !_busy,
              onSubmitted: (_) => _busy ? null : _save(),
              decoration: const InputDecoration(
                labelText: 'Yangi parolni tasdiqlang',
                border: OutlineInputBorder(),
              ),
            ),
            if (_err.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _err,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Bekor qilish'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saqlanmoqda...' : 'Saqlash'),
        ),
      ],
    );
  }
}

// 5. PROFIL SAHIFASI (VIP Premium dizayn + Avatar yuklash + Streak + Statistika)
class ProfilePage extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  const ProfilePage({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _uploadingAvatar = false;

  @override
  void initState() {
    super.initState();
    authSession.addListener(_onAuthChanged);
    if (authSession.isLoggedIn) {
      authSession.refreshMe();
    }
  }

  @override
  void dispose() {
    authSession.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _onAvatarTap() async {
    if (!authSession.isLoggedIn) {
      await _openAuthScreen(context);
      return;
    }
    if (!authSession.isPremium) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.workspace_premium,
              color: Colors.amber, size: 42),
          title: const Text('Premium imkoniyat'),
          content: const Text(
            'Profilga shaxsiy rasm qo‘yish va oltin VIP profil bezagi faqat Premium foydalanuvchilar uchun ochiq.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Yopish'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openPremiumScreen(context);
              },
              icon: const Icon(Icons.workspace_premium, size: 18),
              label: const Text('Premium olish'),
            ),
          ],
        ),
      );
      return;
    }

    final hasAvatar = authSession.avatarUrl.trim().isNotEmpty;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined,
                  color: Colors.amber),
              title: Text(hasAvatar
                  ? 'Profil rasmini almashtirish'
                  : 'Profilga rasm yuklash'),
              onTap: () {
                Navigator.pop(ctx);
                _pickAndUploadAvatar();
              },
            ),
            if (hasAvatar)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Rasmni olib tashlash',
                    style: TextStyle(color: Colors.red)),
                onTap: () {
                  Navigator.pop(ctx);
                  _deleteAvatar();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null) return;

      setState(() => _uploadingAvatar = true);
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/auth/avatar'),
      );
      req.headers.addAll(authSession.authHeaders());
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: file.name.isNotEmpty ? file.name : 'avatar.jpg',
        ),
      );
      final streamed = await req.send();
      final res = await http.Response.fromStream(streamed);
      final data = _decodeJson(res);
      if (!mounted) return;
      if (res.statusCode == 200) {
        if (data['user'] is Map) {
          authSession.updateUser(_asMap(data['user']));
        }
        await authSession.refreshMe();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Profil rasmi yangilandi!'),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_errorDetail(res, 'Rasm yuklashda xatolik')),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.red, content: Text('Xatolik: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _deleteAvatar() async {
    setState(() => _uploadingAvatar = true);
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/auth/avatar'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        if (data['user'] is Map) {
          authSession.updateUser(_asMap(data['user']));
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Profil rasmi olib tashlandi.')),
          );
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _uploadingAvatar = false);
  }

  Future<void> _editNameDialog() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _EditNameDialog(),
    );
    if (!mounted) return;
    if (result == 'updated') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.green,
          content: Text('Profil yangilandi!'),
        ),
      );
    } else if (result == 'expired') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sessiya tugagan. Qayta tizimga kiring.'),
        ),
      );
    }
  }

  Future<void> _changePasswordDialog() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (!mounted) return;
    if (result == 'updated') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.green,
          content: Text('Parol muvaffaqiyatli o‘zgartirildi!'),
        ),
      );
    } else if (result == 'expired') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sessiya tugagan. Qayta tizimga kiring.'),
        ),
      );
    }
  }

  Future<void> _confirmLogout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chiqish'),
        content: const Text('Akkauntdan chiqishni xohlaysizmi?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Yo‘q'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ha, chiqish'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await authSession.logout();
    }
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats = authSession.stats ?? {};
    final points = _asInt(stats['points'] ?? authSession.user?['points']);
    final rank = _asInt(stats['rank']);
    final finished = _asInt(
        stats['books_finished'] ?? authSession.user?['books_finished']);
    final streak = authSession.streakDays;
    final premiumUntil = (authSession.user?['premium_until'] ?? '').toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil'),
        actions: [
          if (authSession.isLoggedIn)
            IconButton(
              tooltip: 'Statistikani yangilash',
              icon: const Icon(Icons.refresh),
              onPressed: () => authSession.refreshMe(),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (authSession.isLoggedIn && authSession.isPremium)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF2B200B),
                    Color(0xFF4A3410),
                    Color(0xFF1F1910),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Colors.amber.withValues(alpha: 0.65),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.amber.withValues(alpha: 0.2),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  GestureDetector(
                    onTap: _uploadingAvatar ? null : _onAvatarTap,
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        _buildUserAvatar(
                          name: authSession.fullName,
                          avatarUrl: authSession.avatarUrl,
                          isPremium: true,
                          radius: 48,
                        ),
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: Colors.amber,
                            shape: BoxShape.circle,
                          ),
                          child: _uploadingAvatar
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.camera_alt,
                                  size: 16, color: Colors.black),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          authSession.fullName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.verified,
                          color: Colors.amber, size: 22),
                    ],
                  ),
                  Text(
                    '@${authSession.username}',
                    style: TextStyle(color: Colors.amber.shade200),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFD54F), Color(0xFFFF8F00)],
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.workspace_premium,
                                size: 15, color: Colors.black),
                            SizedBox(width: 4),
                            Text(
                              'PREMIUM A’ZO',
                              style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (authSession.isAdmin)
                        const Chip(
                          avatar: Icon(Icons.admin_panel_settings,
                              size: 15, color: Colors.orange),
                          label: Text('ADMIN',
                              style: TextStyle(
                                  color: Colors.orange,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  if (premiumUntil.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Muddat: $premiumUntil gacha',
                      style: TextStyle(
                          fontSize: 11.5, color: Colors.amber.shade100),
                    ),
                  ],
                ],
              ),
            )
          else ...[
            const SizedBox(height: 8),
            Center(
              child: GestureDetector(
                onTap: _onAvatarTap,
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    _buildUserAvatar(
                      name: authSession.fullName,
                      isGuest: !authSession.isLoggedIn,
                      radius: 44,
                    ),
                    if (authSession.isLoggedIn)
                      Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade800,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.amber, width: 1.2),
                        ),
                        child: const Icon(Icons.lock,
                            size: 14, color: Colors.amber),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                authSession.isLoggedIn ? authSession.fullName : 'Mehmon',
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
            if (authSession.isLoggedIn)
              Center(
                child: Text(
                  '@${authSession.username}',
                  style: TextStyle(color: Colors.grey.shade500),
                ),
              ),
          ],
          if (authSession.isLoggedIn) ...[
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.45,
              children: [
                _statCard('Kunlik seriya', '$streak kun',
                    Icons.local_fire_department, Colors.deepOrange),
                _statCard('Ballar', '$points', Icons.star_rounded, Colors.amber),
                _statCard('Reyting', rank > 0 ? '#$rank' : '-',
                    Icons.leaderboard, kBrandOrange),
                _statCard('Tugatilgan kitob', '$finished',
                    Icons.menu_book_rounded, Colors.green),
              ],
            ),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.library_books_outlined),
                title: const Text('Javon statistikasi'),
                subtitle: Text(
                  'Jami: ${_asInt(stats['library_count'])} • Saqlangan: ${_asInt(stats['saved_count'])} • O‘qiyapman: ${_asInt(stats['reading_count'])} • Tugatdim: ${_asInt(stats['finished_count'])}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: Icon(
                  authSession.isPremium
                      ? Icons.verified
                      : Icons.workspace_premium,
                  color: authSession.isPremium ? Colors.green : Colors.amber,
                ),
                title: Text(
                  authSession.isPremium
                      ? 'Premium obuna faol'
                      : 'Premium obunaga o‘tish',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  authSession.isPremium
                      ? (premiumUntil.isNotEmpty
                          ? '$premiumUntil gacha amal qiladi'
                          : 'Barcha pullik qismlar, VIP turnirlar va VIP profil ochiq')
                      : 'Chek yuborib pullik qismlar va VIP turnirlarni oching',
                ),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => _openPremiumScreen(context),
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            Center(
              child: Text(
                'Progress, javon, streak va ballarni saqlash uchun kiring',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => _openAuthScreen(context),
              icon: const Icon(Icons.login),
              label: const Text('Kirish / Ro‘yxatdan o‘tish'),
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
          ],
          const SizedBox(height: 16),
          Card(
            child: SwitchListTile(
              secondary: Icon(
                  widget.isDarkMode ? Icons.dark_mode : Icons.light_mode),
              title: const Text('Tungi rejim (Dark Mode)'),
              value: widget.isDarkMode,
              onChanged: (_) => widget.onToggleTheme(),
            ),
          ),
          if (authSession.isLoggedIn) ...[
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Ismni tahrirlash'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: _editNameDialog,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_reset_outlined),
                title: const Text('Parolni o‘zgartirish'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: _changePasswordDialog,
              ),
            ),
          ],
          if (authSession.isAdmin) ...[
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.admin_panel_settings,
                    color: Colors.orange),
                title: const Text('Admin panel',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text(
                    'Kitob, qism, test, cheklar, Pro turnir va sovrinlarni boshqarish'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const AdminPanelPage(),
                    ),
                  );
                },
              ),
            ),
          ],
          if (authSession.isLoggedIn) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _confirmLogout,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.logout),
              label: const Text('Tizimdan chiqish'),
            ),
          ],
        ],
      ),
    );
  }
}

// --- KITOB O'QUVCHI (READER) — DOIMIY SKROLL PROGRESS BILAN ---
class BookReaderPage extends StatefulWidget {
  final Map<String, dynamic> book;
  final List<dynamic> parts;
  final int initialIndex;
  final Map<String, dynamic> initialProgress;

  const BookReaderPage({
    super.key,
    required this.book,
    required this.parts,
    required this.initialIndex,
    this.initialProgress = const {},
  });

  @override
  State<BookReaderPage> createState() => _BookReaderPageState();
}

class _BookReaderPageState extends State<BookReaderPage> {
  double _fontSize = 18;
  int _readerTheme = 1;
  late int _currentIndex;
  late ScrollController _scrollController;
  late Map<String, dynamic> _progressMap;
  Timer? _saveDebounce;

  Map<String, dynamic> get _currentPart => _asMap(widget.parts[_currentIndex]);
  int get _currentPartId => _asInt(_currentPart['id']);
  int get _bookId => _asInt(widget.book['id']);

  double _getSavedOffset(int partId) {
    final entry = _asMap(_progressMap['$partId']);
    if (entry.containsKey('scroll_offset')) {
      return _asDouble(entry['scroll_offset']);
    }
    return _guestPartScrollPositions[partId] ?? 0.0;
  }

  void _setLocalOffset(int partId, double offset) {
    final entry = _asMap(_progressMap['$partId']);
    entry['part_id'] = partId;
    entry['scroll_offset'] = offset;
    _progressMap['$partId'] = entry;
    if (!authSession.isLoggedIn) {
      _guestPartScrollPositions[partId] = offset;
      _guestLastReadPartId[_bookId] = partId;
    }
  }

  @override
  void initState() {
    super.initState();
    _progressMap = Map<String, dynamic>.from(widget.initialProgress);
    _currentIndex = widget.initialIndex.clamp(0, widget.parts.length - 1);
    final initialOffset = _getSavedOffset(_currentPartId);
    _scrollController = ScrollController(initialScrollOffset: initialOffset);
    _scrollController.addListener(_onScroll);
    if (!authSession.isLoggedIn) {
      _guestLastReadPartId[_bookId] = _currentPartId;
    }
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'read',
      scrollOffset: initialOffset,
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final partId = _currentPartId;
    _setLocalOffset(partId, offset);

    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 700), () {
      _sendProgressToServer(
        bookId: _bookId,
        partId: partId,
        mode: 'read',
        scrollOffset: offset,
      );
    });
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    final finalOffset = _scrollController.hasClients
        ? _scrollController.offset
        : _getSavedOffset(_currentPartId);
    _setLocalOffset(_currentPartId, finalOffset);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'read',
      scrollOffset: finalOffset,
      tokenSnapshot: authSession.token,
    );
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _goToPart(int index) {
    if (index < 0 || index >= widget.parts.length) return;
    final targetPart = _asMap(widget.parts[index]);
    if (!_canAccessPart(targetPart)) {
      _showLockedPartDialog(context, targetPart['title']?.toString() ?? 'Qism');
      return;
    }

    _saveDebounce?.cancel();
    if (_scrollController.hasClients) {
      final offset = _scrollController.offset;
      _setLocalOffset(_currentPartId, offset);
      _sendProgressToServer(
        bookId: _bookId,
        partId: _currentPartId,
        mode: 'read',
        scrollOffset: offset,
      );
    }

    final nextPartId = _asInt(targetPart['id']);
    final nextSavedOffset = _getSavedOffset(nextPartId);
    setState(() {
      _currentIndex = index;
    });
    if (!authSession.isLoggedIn) {
      _guestLastReadPartId[_bookId] = nextPartId;
    }
    _sendProgressToServer(
      bookId: _bookId,
      partId: nextPartId,
      mode: 'read',
      scrollOffset: nextSavedOffset,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(nextSavedOffset.clamp(0.0, maxExtent));
    });
  }

  void _showPartsSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView.builder(
        padding: const EdgeInsets.only(bottom: 20),
        itemCount: widget.parts.length,
        itemBuilder: (_, idx) {
          final p = _asMap(widget.parts[idx]);
          final canOpen = _canAccessPart(p);
          final selected = idx == _currentIndex;
          return ListTile(
            leading: canOpen
                ? Icon(
                    selected ? Icons.play_arrow : Icons.menu_book_outlined,
                    color: selected ? kBrandOrange : null,
                  )
                : const Icon(Icons.lock, color: Colors.amber),
            title: Text(
              p['title']?.toString() ?? '${idx + 1}-qism',
              style: TextStyle(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            subtitle: Text(_isPartFree(p)
                ? 'Bepul'
                : (authSession.isPremium ? 'Premium (Ochiq)' : 'Pullik')),
            selected: selected,
            onTap: () {
              Navigator.pop(ctx);
              _goToPart(idx);
            },
          );
        },
      ),
    );
  }

  Color get _bgColor {
    if (_readerTheme == 0) return Colors.white;
    if (_readerTheme == 1) return const Color(0xFFF6EEDB);
    return const Color(0xFF121212);
  }

  Color get _textColor {
    if (_readerTheme == 2) return const Color(0xFFE0E0E0);
    return const Color(0xFF1F1F1F);
  }

  @override
  Widget build(BuildContext context) {
    final part = _currentPart;
    final partTitle = part['title']?.toString() ?? 'Qism';
    final content = (part['content'] ?? '').toString().trim();
    final bodyText = content.isNotEmpty
        ? content
        : 'Bu qism uchun matn hali qo‘shilmagan. Admin panel → Qism bo‘limidan matn kiritishingiz mumkin.';

    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        title: Text(partTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: _bgColor,
        foregroundColor: _textColor,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Qismlar ro‘yxati',
            icon: const Icon(Icons.format_list_bulleted),
            onPressed: _showPartsSheet,
          ),
          IconButton(
            tooltip: 'Shriftni kichiklashtirish',
            icon: const Text('A-',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            onPressed: () {
              setState(() {
                if (_fontSize > 12) _fontSize -= 2;
              });
            },
          ),
          IconButton(
            tooltip: 'Shriftni kattalashtirish',
            icon: const Text('A+',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            onPressed: () {
              setState(() {
                if (_fontSize < 30) _fontSize += 2;
              });
            },
          ),
          PopupMenuButton<int>(
            tooltip: 'Fon rangi',
            icon: const Icon(Icons.palette_outlined),
            onSelected: (val) => setState(() => _readerTheme = val),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('Oq fon')),
              PopupMenuItem(value: 1, child: Text('Sepiya (sariq)')),
              PopupMenuItem(value: 2, child: Text('Qora (tungi)')),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.book['title']?.toString() ?? '',
              style: TextStyle(
                fontSize: 14,
                color: _textColor.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              partTitle,
              style: TextStyle(
                fontSize: _fontSize + 4,
                fontWeight: FontWeight.bold,
                color: _textColor,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              bodyText,
              style: TextStyle(
                fontSize: _fontSize,
                height: 1.7,
                color: _textColor,
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _bgColor,
            border: Border(
              top: BorderSide(color: _textColor.withValues(alpha: 0.12)),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: _currentIndex > 0
                    ? () => _goToPart(_currentIndex - 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
                label: const Text('Oldingi'),
                style: TextButton.styleFrom(foregroundColor: _textColor),
              ),
              Text(
                '${_currentIndex + 1} / ${widget.parts.length}',
                style:
                    TextStyle(fontWeight: FontWeight.bold, color: _textColor),
              ),
              TextButton.icon(
                onPressed: _currentIndex < widget.parts.length - 1
                    ? () => _goToPart(_currentIndex + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
                label: const Text('Keyingi'),
                style: TextButton.styleFrom(foregroundColor: _textColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- HAQIQIY MP3 AUDIO PLEYER (FON REJIMI + UYQU TAYMERI + DOIMIY PROGRESS) ---
class AudioPlayerPage extends StatefulWidget {
  final Map<String, dynamic> book;
  final List<dynamic> parts;
  final int initialIndex;
  final Map<String, dynamic> initialProgress;

  const AudioPlayerPage({
    super.key,
    required this.book,
    required this.parts,
    required this.initialIndex,
    this.initialProgress = const {},
  });

  @override
  State<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends State<AudioPlayerPage> {
  late final AudioPlayer _player;
  late Map<String, dynamic> _progressMap;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;

  late int _currentIndex;
  bool _isPlaying = false;
  bool _isLoadingAudio = false;
  bool _isDragging = false;
  bool _completedHandled = false;
  String _audioError = '';
  String? _loadedUrl;
  double _positionSec = 0;
  double _totalSec = 900;
  double _speed = 1.0;
  Timer? _demoTimer;
  Timer? _progressSaveTimer;
  Timer? _sleepTimer;
  int _sleepRemainingSec = 0;

  Map<String, dynamic> get _currentPart => _asMap(widget.parts[_currentIndex]);
  int get _currentPartId => _asInt(_currentPart['id']);
  int get _bookId => _asInt(widget.book['id']);
  String get _currentAudioUrl =>
      _resolveMediaUrl((_currentPart['audio_url'] ?? '').toString());
  bool get _hasRealAudio => _currentAudioUrl.isNotEmpty;

  double _getSavedAudioPos(int partId) {
    final entry = _asMap(_progressMap['$partId']);
    if (entry.containsKey('audio_position_sec')) {
      return _asDouble(entry['audio_position_sec']);
    }
    return _guestPartAudioPositions[partId] ?? 0.0;
  }

  void _setLocalAudioPos(int partId, double sec) {
    final safe = sec < 0 ? 0.0 : sec;
    final entry = _asMap(_progressMap['$partId']);
    entry['part_id'] = partId;
    entry['audio_position_sec'] = safe;
    _progressMap['$partId'] = entry;
    if (!authSession.isLoggedIn) {
      _guestPartAudioPositions[partId] = safe;
      _guestLastListenedPartId[_bookId] = partId;
    }
  }

  AudioSource _buildAudioSource(String url) {
    final coverUrl =
        _resolveMediaUrl((widget.book['cover_url'] ?? '').toString());
    return AudioSource.uri(
      Uri.parse(url),
      tag: MediaItem(
        id: '$_bookId-$_currentPartId',
        album: (widget.book['title'] ?? 'Mutolaaxona').toString(),
        title: (_currentPart['title'] ?? 'Audio kitob').toString(),
        artist: (widget.book['author'] ?? 'Mutolaaxona').toString(),
        artUri: coverUrl.isNotEmpty ? Uri.tryParse(coverUrl) : null,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer();
    _progressMap = Map<String, dynamic>.from(widget.initialProgress);
    _currentIndex = widget.initialIndex.clamp(0, widget.parts.length - 1);
    _loadCurrentPartDefaults();
    _positionSec = _getSavedAudioPos(_currentPartId).clamp(0.0, _totalSec);
    if (!authSession.isLoggedIn) {
      _guestLastListenedPartId[_bookId] = _currentPartId;
    }

    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: _positionSec,
    );

    _progressSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_isPlaying) {
        _setLocalAudioPos(_currentPartId, _positionSec);
        _sendProgressToServer(
          bookId: _bookId,
          partId: _currentPartId,
          mode: 'audio',
          audioPositionSec: _positionSec,
        );
      }
    });

    _durSub = _player.durationStream.listen((d) {
      if (!mounted || !_hasRealAudio || d == null) return;
      if (d.inMilliseconds > 0) {
        setState(() {
          _totalSec = d.inMilliseconds / 1000.0;
          if (_positionSec > _totalSec) _positionSec = _totalSec;
        });
      }
    });

    _posSub = _player.positionStream.listen((p) {
      if (!mounted || !_hasRealAudio || _isDragging) return;
      final sec = p.inMilliseconds / 1000.0;
      setState(() {
        _positionSec = _totalSec > 0 ? sec.clamp(0.0, _totalSec) : sec;
      });
    });

    _stateSub = _player.playerStateStream.listen((state) {
      if (!mounted || !_hasRealAudio) return;
      final isDone = state.processingState == ProcessingState.completed;
      setState(() {
        _isPlaying = state.playing && !isDone;
      });
      if (isDone && !_completedHandled) {
        _completedHandled = true;
        _handleTrackComplete();
      } else if (!isDone) {
        _completedHandled = false;
      }
    });

    if (_hasRealAudio) {
      _preloadCurrentAudio();
    }
  }

  @override
  void dispose() {
    _demoTimer?.cancel();
    _progressSaveTimer?.cancel();
    _sleepTimer?.cancel();
    _setLocalAudioPos(_currentPartId, _positionSec);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: _positionSec,
      tokenSnapshot: authSession.token,
    );
    _durSub?.cancel();
    _posSub?.cancel();
    _stateSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  void _setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      setState(() => _sleepRemainingSec = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Uyqu taymeri o‘chirildi.')),
      );
      return;
    }
    setState(() => _sleepRemainingSec = minutes * 60);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Audio $minutes daqiqadan keyin to‘xtaydi.')),
    );
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_sleepRemainingSec <= 1) {
        t.cancel();
        setState(() => _sleepRemainingSec = 0);
        await _pauseForSleepTimer();
      } else {
        setState(() => _sleepRemainingSec -= 1);
      }
    });
  }

  Future<void> _pauseForSleepTimer() async {
    _demoTimer?.cancel();
    if (_hasRealAudio && _isPlaying) {
      try {
        await _player.pause();
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _isPlaying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.indigo,
          content: Text('Uyqu taymeri tugadi — audio to‘xtatildi.'),
        ),
      );
    }
    _setLocalAudioPos(_currentPartId, _positionSec);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: _positionSec,
    );
  }

  void _showSleepTimerSheet() {
    final options = [0, 5, 15, 30, 45, 60];
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          const ListTile(
            leading: Icon(Icons.bedtime_outlined),
            title: Text('Uyqu taymeri (Sleep Timer)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Tanlangan vaqtdan keyin audio avtomatik to‘xtaydi'),
          ),
          for (final min in options)
            ListTile(
              leading: Icon(
                  min == 0 ? Icons.timer_off_outlined : Icons.timer_outlined),
              title: Text(min == 0 ? 'O‘chirish' : '$min daqiqa'),
              onTap: () {
                Navigator.pop(ctx);
                _setSleepTimer(min);
              },
            ),
        ],
      ),
    );
  }

  void _loadCurrentPartDefaults() {
    final dur = _asInt(_currentPart['duration_min']);
    _totalSec = (dur > 0 ? dur : 15) * 60.0;
  }

  Future<void> _preloadCurrentAudio() async {
    final url = _currentAudioUrl;
    if (url.isEmpty) return;
    try {
      final startAt = (_positionSec > 0 && _positionSec < _totalSec - 1)
          ? _positionSec
          : 0.0;
      await _player.setAudioSource(
        _buildAudioSource(url),
        initialPosition: Duration(milliseconds: (startAt * 1000).toInt()),
      );
      if (mounted && _currentAudioUrl == url) {
        _loadedUrl = url;
      }
    } catch (_) {}
  }

  void _startDemoTimer() {
    _demoTimer?.cancel();
    _demoTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _positionSec += _speed;
        if (_positionSec >= _totalSec) {
          _demoTimer?.cancel();
          _handleTrackComplete();
        }
      });
    });
  }

  void _handleTrackComplete() {
    _setLocalAudioPos(_currentPartId, 0);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: 0,
    );
    if (_currentIndex < widget.parts.length - 1 &&
        _canAccessPart(_asMap(widget.parts[_currentIndex + 1]))) {
      _goToPart(_currentIndex + 1, autoPlay: true, fromBeginning: true);
    } else {
      setState(() {
        _positionSec = 0;
        _isPlaying = false;
      });
    }
  }

  Future<void> _togglePlay() async {
    if (!_hasRealAudio) {
      if (!_isPlaying && _positionSec >= _totalSec - 1) {
        _positionSec = 0;
      }
      setState(() => _isPlaying = !_isPlaying);
      if (_isPlaying) {
        _startDemoTimer();
      } else {
        _demoTimer?.cancel();
        _setLocalAudioPos(_currentPartId, _positionSec);
        _sendProgressToServer(
          bookId: _bookId,
          partId: _currentPartId,
          mode: 'audio',
          audioPositionSec: _positionSec,
        );
      }
      return;
    }

    setState(() => _audioError = '');
    try {
      if (_isPlaying) {
        await _player.pause();
        _setLocalAudioPos(_currentPartId, _positionSec);
        _sendProgressToServer(
          bookId: _bookId,
          partId: _currentPartId,
          mode: 'audio',
          audioPositionSec: _positionSec,
        );
        return;
      }
      final url = _currentAudioUrl;
      final startAt = (_positionSec > 0 && _positionSec < _totalSec - 1)
          ? _positionSec
          : 0.0;
      if (_loadedUrl != url) {
        setState(() => _isLoadingAudio = true);
        await _player.setAudioSource(
          _buildAudioSource(url),
          initialPosition: Duration(milliseconds: (startAt * 1000).toInt()),
        );
        _loadedUrl = url;
      } else if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.setSpeed(_speed);
      await _player.play();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _audioError = 'Audioni ijro etib bo‘lmadi: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingAudio = false);
    }
  }

  Future<void> _goToPart(int index,
      {bool autoPlay = false, bool fromBeginning = false}) async {
    if (index < 0 || index >= widget.parts.length) return;
    final target = _asMap(widget.parts[index]);
    if (!_canAccessPart(target)) {
      _demoTimer?.cancel();
      try {
        await _player.stop();
      } catch (_) {}
      if (!mounted) return;
      setState(() => _isPlaying = false);
      _showLockedPartDialog(context, target['title']?.toString() ?? 'Qism');
      return;
    }

    _setLocalAudioPos(_currentPartId, _positionSec);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: _positionSec,
    );

    _demoTimer?.cancel();
    try {
      await _player.stop();
    } catch (_) {}
    if (!mounted) return;

    final nextPartId = _asInt(target['id']);
    setState(() {
      _currentIndex = index;
      _loadedUrl = null;
      _audioError = '';
      _isPlaying = false;
      _completedHandled = false;
      _loadCurrentPartDefaults();
      _positionSec = fromBeginning
          ? 0
          : _getSavedAudioPos(nextPartId).clamp(0.0, _totalSec);
    });
    if (!authSession.isLoggedIn) {
      _guestLastListenedPartId[_bookId] = nextPartId;
    }
    _sendProgressToServer(
      bookId: _bookId,
      partId: nextPartId,
      mode: 'audio',
      audioPositionSec: _positionSec,
    );

    if (autoPlay) {
      await _togglePlay();
    } else if (_hasRealAudio) {
      await _preloadCurrentAudio();
    }
  }

  Future<void> _seekTo(double seconds) async {
    final safeMax = _totalSec > 0 ? _totalSec : 1.0;
    final target = seconds.clamp(0.0, safeMax);
    setState(() => _positionSec = target);
    _setLocalAudioPos(_currentPartId, target);
    _sendProgressToServer(
      bookId: _bookId,
      partId: _currentPartId,
      mode: 'audio',
      audioPositionSec: target,
    );
    if (_hasRealAudio && _loadedUrl == _currentAudioUrl) {
      try {
        await _player.seek(Duration(milliseconds: (target * 1000).toInt()));
      } catch (_) {}
    }
  }

  Future<void> _cycleSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 2.0];
    final idx = speeds.indexOf(_speed);
    final nextSpeed = speeds[(idx + 1) % speeds.length];
    setState(() => _speed = nextSpeed);
    if (_hasRealAudio) {
      try {
        await _player.setSpeed(nextSpeed);
      } catch (_) {}
    }
  }

  void _showPartsSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView.builder(
        padding: const EdgeInsets.only(bottom: 20),
        itemCount: widget.parts.length,
        itemBuilder: (_, idx) {
          final p = _asMap(widget.parts[idx]);
          final canOpen = _canAccessPart(p);
          final hasMp3 = _hasAudioUrl(p);
          final selected = idx == _currentIndex;
          return ListTile(
            leading: canOpen
                ? Icon(
                    selected ? Icons.graphic_eq : Icons.headphones_outlined,
                    color: selected ? kBrandOrange : null,
                  )
                : const Icon(Icons.lock, color: Colors.amber),
            title: Text(
              p['title']?.toString() ?? '${idx + 1}-qism',
              style: TextStyle(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            subtitle: Text(
              '${_asInt(p['duration_min'], 15)} daq • ${_isPartFree(p) ? 'Bepul' : (authSession.isPremium ? 'Premium' : 'Pullik')} • ${hasMp3 ? 'MP3' : 'Demo'}',
            ),
            selected: selected,
            onTap: () {
              Navigator.pop(ctx);
              _goToPart(idx, autoPlay: _isPlaying);
            },
          );
        },
      ),
    );
  }

  String _formatDuration(double totalSeconds) {
    final s = totalSeconds.toInt();
    final hours = s ~/ 3600;
    final mins = (s % 3600) ~/ 60;
    final secs = s % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final bookTitle = widget.book['title'] ?? 'Audio kitob';
    final author = widget.book['author'] ?? '';
    final partTitle = _currentPart['title']?.toString() ?? '';
    final safeMax = _totalSec > 0 ? _totalSec : 1.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio pleyer'),
        actions: [
          IconButton(
            tooltip: 'Uyqu taymeri',
            icon: Icon(
              _sleepRemainingSec > 0 ? Icons.bedtime : Icons.bedtime_outlined,
              color: _sleepRemainingSec > 0 ? Colors.amber : null,
            ),
            onPressed: _showSleepTimerSheet,
          ),
          IconButton(
            tooltip: 'Qismlar ro‘yxati',
            icon: const Icon(Icons.format_list_bulleted),
            onPressed: _showPartsSheet,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: kBrandOrange.withValues(alpha: 0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: _buildBookCover(
                widget.book,
                width: 190,
                height: 190,
                radius: 24,
                iconSize: 82,
                fallbackIcon: Icons.headphones_rounded,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              bookTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              partTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 15,
                  color: kBrandOrange,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              author,
              style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
            ),
            const SizedBox(height: 10),
            Chip(
              avatar: Icon(
                _hasRealAudio ? Icons.graphic_eq : Icons.info_outline,
                size: 16,
                color: _hasRealAudio ? Colors.green : Colors.amber,
              ),
              label: Text(
                _hasRealAudio
                    ? 'Haqiqiy MP3 audio (fon rejimi faol)'
                    : 'Audio fayl yo‘q (demo rejim)',
                style: const TextStyle(fontSize: 12),
              ),
              visualDensity: VisualDensity.compact,
            ),
            if (_audioError.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _audioError,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
            const SizedBox(height: 18),
            Slider(
              value: _positionSec.clamp(0.0, safeMax),
              max: safeMax,
              onChanged: (val) {
                setState(() {
                  _isDragging = true;
                  _positionSec = val;
                });
              },
              onChangeEnd: (val) {
                _isDragging = false;
                _seekTo(val);
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_formatDuration(_positionSec)),
                Text(_formatDuration(safeMax)),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 32,
                  tooltip: 'Oldingi qism',
                  icon: const Icon(Icons.skip_previous),
                  onPressed: _currentIndex > 0
                      ? () =>
                          _goToPart(_currentIndex - 1, autoPlay: _isPlaying)
                      : null,
                ),
                IconButton(
                  iconSize: 34,
                  tooltip: '10 soniya orqaga',
                  icon: const Icon(Icons.replay_10),
                  onPressed: () => _seekTo(_positionSec - 10),
                ),
                const SizedBox(width: 8),
                FloatingActionButton.large(
                  onPressed: _isLoadingAudio ? null : _togglePlay,
                  child: _isLoadingAudio
                      ? const CircularProgressIndicator()
                      : Icon(
                          _isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 46,
                        ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  iconSize: 34,
                  tooltip: '10 soniya oldinga',
                  icon: const Icon(Icons.forward_10),
                  onPressed: () => _seekTo(_positionSec + 10),
                ),
                IconButton(
                  iconSize: 32,
                  tooltip: 'Keyingi qism',
                  icon: const Icon(Icons.skip_next),
                  onPressed: _currentIndex < widget.parts.length - 1
                      ? () =>
                          _goToPart(_currentIndex + 1, autoPlay: _isPlaying)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _cycleSpeed,
                  icon: const Icon(Icons.speed, size: 18),
                  label: Text('${_speed}x'),
                ),
                OutlinedButton.icon(
                  onPressed: _showSleepTimerSheet,
                  icon: Icon(
                    Icons.bedtime_outlined,
                    size: 18,
                    color: _sleepRemainingSec > 0 ? Colors.amber : null,
                  ),
                  label: Text(
                    _sleepRemainingSec > 0
                        ? _formatDuration(_sleepRemainingSec.toDouble())
                        : 'Taymer',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _showPartsSheet,
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: Text('${_currentIndex + 1}/${widget.parts.length}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// --- MAVJUD KITOB RASMINI TAHRIRLASH OYNASI ---
class _EditCoverDialog extends StatefulWidget {
  final Map<String, dynamic> book;

  const _EditCoverDialog({required this.book});

  @override
  State<_EditCoverDialog> createState() => _EditCoverDialogState();
}

class _EditCoverDialogState extends State<_EditCoverDialog> {
  late final TextEditingController _ctrl;
  bool _uploading = false;
  bool _saving = false;
  String _status = '';
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: (widget.book['cover_url'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _setStatus(String text, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _status = text;
      _isError = isError;
    });
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final url = await _pickAndUploadCover(_setStatus);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url != null && url.isNotEmpty) {
        _ctrl.text = url;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final bookId = _asInt(widget.book['id']);
    try {
      final res = await http.patch(
        Uri.parse('$baseUrl/admin/books/$bookId/cover'),
        headers: authSession.authHeaders(jsonContent: true),
        body: jsonEncode({'cover_url': _ctrl.text.trim()}),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, true);
      } else {
        if (res.statusCode == 401) authSession.clearSession();
        _setStatus(_errorDetail(res, 'Saqlashda xatolik: ${res.statusCode}'),
            isError: true);
        setState(() => _saving = false);
      }
    } catch (_) {
      _setStatus('Server bilan aloqa xatosi.', isError: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.book['title'] ?? 'Kitob'} rasmi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildBookCover(
              {'cover_url': _ctrl.text.trim()},
              width: 110,
              height: 155,
              radius: 12,
              iconSize: 42,
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _uploading ? null : _upload,
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file),
                label:
                    Text(_uploading ? 'Yuklanmoqda...' : 'Fayldan rasm yuklash'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Rasm URL (yoki yuklangan yo‘l)',
                border: const OutlineInputBorder(),
                suffixIcon: _ctrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _status,
                style: TextStyle(
                  color: _isError ? Colors.red : Colors.green,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Bekor qilish'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saqlanmoqda...' : 'Saqlash'),
        ),
      ],
    );
  }
}

// --- MAVJUD QISM AUDIOSINI (MP3) TAHRIRLASH OYNASI ---
class _EditPartAudioDialog extends StatefulWidget {
  final Map<String, dynamic> part;

  const _EditPartAudioDialog({required this.part});

  @override
  State<_EditPartAudioDialog> createState() => _EditPartAudioDialogState();
}

class _EditPartAudioDialogState extends State<_EditPartAudioDialog> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _durCtrl;
  bool _uploading = false;
  bool _saving = false;
  String _status = '';
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(
      text: (widget.part['audio_url'] ?? '').toString(),
    );
    _durCtrl = TextEditingController(
      text: '${_asInt(widget.part['duration_min'])}',
    );
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _durCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String text, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _status = text;
      _isError = isError;
    });
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final url = await _pickAndUploadAudio(_setStatus);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (url != null && url.isNotEmpty) {
        _urlCtrl.text = url;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final partId = _asInt(widget.part['id']);
    try {
      final res = await http.patch(
        Uri.parse('$baseUrl/admin/parts/$partId/audio'),
        headers: authSession.authHeaders(jsonContent: true),
        body: jsonEncode({
          'audio_url': _urlCtrl.text.trim(),
          'duration_min': int.tryParse(_durCtrl.text.trim()) ?? 0,
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, true);
      } else {
        if (res.statusCode == 401) authSession.clearSession();
        _setStatus(_errorDetail(res, 'Saqlashda xatolik: ${res.statusCode}'),
            isError: true);
        setState(() => _saving = false);
      }
    } catch (_) {
      _setStatus('Server bilan aloqa xatosi.', isError: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.part['title'] ?? 'Qism'} — Audio'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _uploading ? null : _upload,
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file),
                label: Text(_uploading
                    ? 'Yuklanmoqda...'
                    : 'Fayldan MP3 / Audio yuklash'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Audio URL (yoki yuklangan yo‘l)',
                border: const OutlineInputBorder(),
                suffixIcon: _urlCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _urlCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _durCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Davomiyligi (daqiqa, taxminan)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _status,
                style: TextStyle(
                  color: _isError ? Colors.red : Colors.green,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Bekor qilish'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saqlanmoqda...' : 'Saqlash'),
        ),
      ],
    );
  }
}

// --- ILOVA ICHIDAGI ADMIN PANEL (7 TAB: KITOB, QISM, TEST, CHEKLAR, TURNIR, SAVOLLAR, SOVRINLAR) ---
class AdminPanelPage extends StatefulWidget {
  const AdminPanelPage({super.key});

  @override
  State<AdminPanelPage> createState() => _AdminPanelPageState();
}

class _AdminPanelPageState extends State<AdminPanelPage> {
  List<dynamic> _books = [];
  bool _loadingBooks = true;
  int? _selectedBookId;
  List<dynamic> _parts = [];
  bool _loadingParts = false;
  int _tournamentRefreshTrigger = 0;

  final _bookTitleCtrl = TextEditingController();
  final _bookAuthorCtrl = TextEditingController();
  final _bookCoverCtrl = TextEditingController();
  final _bookDescCtrl = TextEditingController();
  final _bookDurationCtrl = TextEditingController(text: '300');
  String _selectedCategory = 'Badiiy';
  bool _isUploadingCover = false;

  final _partNumberCtrl = TextEditingController(text: '1');
  final _partTitleCtrl = TextEditingController();
  final _partDurationCtrl = TextEditingController(text: '20');
  final _partAudioCtrl = TextEditingController();
  final _partContentCtrl = TextEditingController();
  bool _partIsFree = true;
  bool _isUploadingAudio = false;

  @override
  void initState() {
    super.initState();
    if (authSession.isAdmin) {
      _fetchBooks();
    }
  }

  @override
  void dispose() {
    _bookTitleCtrl.dispose();
    _bookAuthorCtrl.dispose();
    _bookCoverCtrl.dispose();
    _bookDescCtrl.dispose();
    _bookDurationCtrl.dispose();
    _partNumberCtrl.dispose();
    _partTitleCtrl.dispose();
    _partDurationCtrl.dispose();
    _partAudioCtrl.dispose();
    _partContentCtrl.dispose();
    super.dispose();
  }

  void _showMsg(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.red : Colors.green,
      ),
    );
  }

  void _handleAdminError(http.Response res, String fallback) {
    if (res.statusCode == 401) {
      authSession.clearSession();
    }
    _showMsg(_errorDetail(res, fallback), isError: true);
    if (res.statusCode == 401 && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _uploadNewBookCover() async {
    setState(() => _isUploadingCover = true);
    final url = await _pickAndUploadCover(_showMsg);
    if (!mounted) return;
    setState(() {
      _isUploadingCover = false;
      if (url != null && url.isNotEmpty) {
        _bookCoverCtrl.text = url;
      }
    });
  }

  Future<void> _editExistingBookCover(Map<String, dynamic> book) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _EditCoverDialog(book: book),
    );
    if (changed == true) {
      _showMsg('Kitob rasmi yangilandi!');
      await _fetchBooks();
    }
  }

  Future<void> _uploadNewPartAudio() async {
    setState(() => _isUploadingAudio = true);
    final url = await _pickAndUploadAudio(_showMsg);
    if (!mounted) return;
    setState(() {
      _isUploadingAudio = false;
      if (url != null && url.isNotEmpty) {
        _partAudioCtrl.text = url;
      }
    });
  }

  Future<void> _editExistingPartAudio(Map<String, dynamic> part) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _EditPartAudioDialog(part: part),
    );
    if (changed == true) {
      _showMsg('Qism audiosi yangilandi!');
      await _fetchPartsForSelectedBook();
    }
  }

  Future<void> _fetchBooks() async {
    setState(() => _loadingBooks = true);
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/books'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        _books = List<dynamic>.from(data['books'] ?? []);
        if (_books.isNotEmpty) {
          final exists =
              _books.any((b) => _asInt(_asMap(b)['id']) == _selectedBookId);
          if (!exists) {
            _selectedBookId = _asInt(_asMap(_books.first)['id']);
          }
          await _fetchPartsForSelectedBook();
        } else {
          _selectedBookId = null;
          _parts = [];
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingBooks = false);
  }

  Future<void> _fetchPartsForSelectedBook() async {
    if (_selectedBookId == null) return;
    setState(() => _loadingParts = true);
    try {
      final res =
          await http.get(Uri.parse('$baseUrl/books/$_selectedBookId/parts'));
      if (res.statusCode == 200) {
        final data = _decodeJson(res);
        _parts = List<dynamic>.from(data['parts'] ?? []);
        _partNumberCtrl.text = '${_parts.length + 1}';
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingParts = false);
  }

  Future<void> _addBook() async {
    if (_bookTitleCtrl.text.trim().isEmpty ||
        _bookAuthorCtrl.text.trim().isEmpty) {
      _showMsg('Kitob nomi va muallifini kiriting!', isError: true);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/books'),
        headers: authSession.authHeaders(jsonContent: true),
        body: jsonEncode({
          'title': _bookTitleCtrl.text.trim(),
          'author': _bookAuthorCtrl.text.trim(),
          'category': _selectedCategory,
          'cover_url': _bookCoverCtrl.text.trim(),
          'description': _bookDescCtrl.text.trim(),
          'duration_min': int.tryParse(_bookDurationCtrl.text.trim()) ?? 0,
        }),
      );
      if (res.statusCode == 200) {
        _bookTitleCtrl.clear();
        _bookAuthorCtrl.clear();
        _bookCoverCtrl.clear();
        _bookDescCtrl.clear();
        _showMsg(
            'Kitob qo‘shildi! Endi "Qism" bo‘limidan bob qo‘shishingiz mumkin.');
        await _fetchBooks();
      } else {
        _handleAdminError(res, 'Xatolik: ${res.statusCode}');
      }
    } catch (_) {
      _showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _deleteBook(Map<String, dynamic> book) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kitobni o‘chirish'),
        content: Text(
          '"${book['title'] ?? ''}" va uning barcha qismlari o‘chiriladi. Davom etasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor qilish'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('O‘chirish'),
          ),
        ],
      ),
    );
    if (yes != true) return;

    final bookId = _asInt(book['id']);
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/admin/books/$bookId'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        _showMsg('Kitob o‘chirildi');
        await _fetchBooks();
      } else {
        _handleAdminError(res, 'O‘chirishda xatolik: ${res.statusCode}');
      }
    } catch (_) {
      _showMsg('O‘chirishda xatolik', isError: true);
    }
  }

  Future<void> _addPart() async {
    if (_selectedBookId == null) {
      _showMsg('Avval kitob yarating!', isError: true);
      return;
    }
    if (_partTitleCtrl.text.trim().isEmpty) {
      _showMsg('Qism nomini kiriting!', isError: true);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/admin/books/$_selectedBookId/parts'),
        headers: authSession.authHeaders(jsonContent: true),
        body: jsonEncode({
          'part_number': int.tryParse(_partNumberCtrl.text.trim()) ?? 1,
          'title': _partTitleCtrl.text.trim(),
          'duration_min': int.tryParse(_partDurationCtrl.text.trim()) ?? 0,
          'audio_url': _partAudioCtrl.text.trim(),
          'content': _partContentCtrl.text.trim(),
          'is_free': _partIsFree,
        }),
      );
      if (res.statusCode == 200) {
        _partTitleCtrl.clear();
        _partAudioCtrl.clear();
        _partContentCtrl.clear();
        _partIsFree = true;
        _showMsg('Yangi qism qo‘shildi!');
        await _fetchBooks();
      } else {
        _handleAdminError(res, 'Xatolik: ${res.statusCode}');
      }
    } catch (_) {
      _showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _togglePartFree(int partId) async {
    try {
      final res = await http.patch(
        Uri.parse('$baseUrl/admin/parts/$partId/toggle-free'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        _showMsg('Qism holati o‘zgartirildi');
        await _fetchPartsForSelectedBook();
      } else {
        _handleAdminError(res, 'Holatni o‘zgartirishda xatolik');
      }
    } catch (_) {
      _showMsg('Holatni o‘zgartirishda xatolik', isError: true);
    }
  }

  Future<void> _deletePart(int partId) async {
    try {
      final res = await http.delete(
        Uri.parse('$baseUrl/admin/parts/$partId'),
        headers: authSession.authHeaders(),
      );
      if (res.statusCode == 200) {
        _showMsg('Qism o‘chirildi');
        await _fetchBooks();
      } else {
        _handleAdminError(res, 'O‘chirishda xatolik');
      }
    } catch (_) {
      _showMsg('O‘chirishda xatolik', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!authSession.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin Panel')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Bu bo‘lim faqat admin akkaunti uchun ruxsat etilgan.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final validBookId =
        _books.any((b) => _asInt(_asMap(b)['id']) == _selectedBookId)
            ? _selectedBookId
            : null;

    return DefaultTabController(
      length: 7,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin Panel'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(icon: Icon(Icons.menu_book), text: 'Kitob'),
              Tab(icon: Icon(Icons.layers), text: 'Qism'),
              Tab(icon: Icon(Icons.quiz_outlined), text: 'Test'),
              Tab(icon: Icon(Icons.receipt_long), text: 'Cheklar'),
              Tab(icon: Icon(Icons.emoji_events), text: 'Turnir'),
              Tab(icon: Icon(Icons.help_outline), text: 'Savollar'),
              Tab(icon: Icon(Icons.card_giftcard), text: 'Sovrinlar'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // 1-TAB: KITOBLAR VA RASMLAR
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('Yangi kitob qo‘shish',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildBookCover(
                      {'cover_url': _bookCoverCtrl.text.trim()},
                      width: 78,
                      height: 110,
                      radius: 10,
                      iconSize: 32,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OutlinedButton.icon(
                            onPressed:
                                _isUploadingCover ? null : _uploadNewBookCover,
                            icon: _isUploadingCover
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.upload_file),
                            label: Text(_isUploadingCover
                                ? 'Yuklanmoqda...'
                                : 'Fayldan rasm yuklash'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _bookCoverCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Yoki rasm URL',
                              isDense: true,
                              border: const OutlineInputBorder(),
                              suffixIcon: _bookCoverCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: () {
                                        _bookCoverCtrl.clear();
                                        setState(() {});
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _bookTitleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Kitob nomi',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bookAuthorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Muallif',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _selectedCategory,
                  decoration: const InputDecoration(
                    labelText: 'Toifa',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Badiiy', child: Text('Badiiy')),
                    DropdownMenuItem(value: 'Bolalar', child: Text('Bolalar')),
                    DropdownMenuItem(
                        value: 'Shaxsiy rivojlanish',
                        child: Text('Shaxsiy rivojlanish')),
                    DropdownMenuItem(value: 'Tarix', child: Text('Tarix')),
                    DropdownMenuItem(value: 'Biznes', child: Text('Biznes')),
                    DropdownMenuItem(value: 'Ilmiy', child: Text('Ilmiy')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedCategory = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bookDurationCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Umumiy davomiyligi (daqiqa)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bookDescCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Kitob haqida tavsif',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _addBook,
                  icon: const Icon(Icons.save),
                  label: const Text('Kitobni saqlash'),
                ),
                const Divider(height: 36),
                const Text('Mavjud kitoblar',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_loadingBooks)
                  const Center(child: CircularProgressIndicator())
                else
                  ..._books.map((item) {
                    final b = _asMap(item);
                    return Card(
                      child: ListTile(
                        leading: _buildBookCover(
                          b,
                          width: 40,
                          height: 56,
                          radius: 8,
                          iconSize: 20,
                        ),
                        title: Text(b['title'] ?? ''),
                        subtitle: Text(
                            '${b['author'] ?? ''} • ${_asInt(b['parts_count'])} qism'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Rasm qo‘yish / almashtirish',
                              icon: const Icon(
                                Icons.add_photo_alternate_outlined,
                                color: kBrandOrange,
                              ),
                              onPressed: () => _editExistingBookCover(b),
                            ),
                            IconButton(
                              tooltip: 'Kitobni o‘chirish',
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () => _deleteBook(b),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),

            // 2-TAB: KITOB QISMLARI VA MP3 AUDIO
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('Kitobga qism (bob) qo‘shish',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                if (_books.isEmpty)
                  const Text('Avval "Kitob" bo‘limida kitob qo‘shing.')
                else ...[
                  DropdownButtonFormField<int>(
                    value: validBookId,
                    decoration: const InputDecoration(
                      labelText: 'Kitobni tanlang',
                      border: OutlineInputBorder(),
                    ),
                    items: _books.map((item) {
                      final b = _asMap(item);
                      return DropdownMenuItem<int>(
                        value: _asInt(b['id']),
                        child: Text(b['title'] ?? 'Kitob'),
                      );
                    }).toList(),
                    onChanged: (v) {
                      setState(() => _selectedBookId = v);
                      _fetchPartsForSelectedBook();
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _partNumberCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Qism №',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _partDurationCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Vaqt (daqiqa)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _partTitleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Qism nomi (masalan: 4-qism: Yangi bob)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _isUploadingAudio ? null : _uploadNewPartAudio,
                    icon: _isUploadingAudio
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.audio_file_outlined),
                    label: Text(_isUploadingAudio
                        ? 'Audio yuklanmoqda...'
                        : 'Fayldan MP3 / Audio yuklash'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _partAudioCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Audio URL (ixtiyoriy)',
                      border: const OutlineInputBorder(),
                      prefixIcon: Icon(
                        _partAudioCtrl.text.trim().isNotEmpty
                            ? Icons.check_circle
                            : Icons.link,
                        color: _partAudioCtrl.text.trim().isNotEmpty
                            ? Colors.green
                            : null,
                      ),
                      suffixIcon: _partAudioCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _partAudioCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _partContentCtrl,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Qism matni (Reader uchun)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_partIsFree
                        ? 'Bepul qism (hamma o‘qiy oladi)'
                        : 'Pullik qism (qulflangan)'),
                    value: _partIsFree,
                    onChanged: (v) => setState(() => _partIsFree = v),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _addPart,
                    icon: const Icon(Icons.add),
                    label: const Text('Qismni saqlash'),
                  ),
                  const Divider(height: 36),
                  const Text('Shu kitobning qismlari',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (_loadingParts)
                    const Center(child: CircularProgressIndicator())
                  else if (_parts.isEmpty)
                    const Text('Bu kitobda hali qismlar yo‘q.')
                  else
                    ..._parts.map((item) {
                      final p = _asMap(item);
                      final free = _isPartFree(p);
                      final hasMp3 = _hasAudioUrl(p);
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text('${_asInt(p['part_number'])}'),
                          ),
                          title: Text(p['title'] ?? ''),
                          subtitle: Text(
                            '${_asInt(p['duration_min'])} daq • ${free ? 'Bepul' : 'Pullik'} • ${hasMp3 ? 'MP3' : 'Audio yo‘q'}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: hasMp3
                                    ? 'MP3 almashtirish / o‘chirish'
                                    : 'MP3 audio yuklash',
                                icon: Icon(
                                  Icons.library_music,
                                  color: hasMp3 ? kBrandOrange : Colors.grey,
                                ),
                                onPressed: () => _editExistingPartAudio(p),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip:
                                    free ? 'Pullik qilish' : 'Bepul qilish',
                                icon: Icon(
                                  free ? Icons.lock_open : Icons.lock,
                                  color: free ? Colors.green : Colors.amber,
                                ),
                                onPressed: () =>
                                    _togglePartFree(_asInt(p['id'])),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Qismni o‘chirish',
                                icon:
                                    const Icon(Icons.delete, color: Colors.red),
                                onPressed: () => _deletePart(_asInt(p['id'])),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ],
            ),

            // 3-TAB: KITOB TESTLARI
            AdminQuizTab(
              baseUrl: baseUrl,
              books: _books,
              authHeaders: authSession.authHeaders,
              showMsg: _showMsg,
            ),

            // 4-TAB: PREMIUM CHEKLAR VA KARTA SOZLAMALARI
            AdminReceiptsTab(
              baseUrl: baseUrl,
              authHeaders: authSession.authHeaders,
              showMsg: _showMsg,
            ),

            // 5-TAB: PRO TURNIR YARATISH
            AdminProTournamentsTab(
              baseUrl: baseUrl,
              authHeaders: authSession.authHeaders,
              showMsg: _showMsg,
              onTournamentsChanged: () {
                if (mounted) {
                  setState(() => _tournamentRefreshTrigger++);
                }
              },
            ),

            // 6-TAB: TURNIR SAVOLLARI BAZASI
            AdminTournamentQuestionsTab(
              baseUrl: baseUrl,
              authHeaders: authSession.authHeaders,
              showMsg: _showMsg,
              refreshTrigger: _tournamentRefreshTrigger,
            ),

            // 7-TAB: TURNIR SOVRINLARI VA G'OLIBLAR
            AdminPrizeClaimsTab(
              baseUrl: baseUrl,
              authHeaders: authSession.authHeaders,
              showMsg: _showMsg,
            ),
          ],
        ),
      ),
    );
  }
}
