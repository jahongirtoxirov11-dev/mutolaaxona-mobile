import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const Color _apOrange = Color(0xFFFF8C42);
const Color _apDeepOrange = Color(0xFFE65C1C);

Map<String, dynamic> _apDecode(http.Response res) {
  try {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return {};
}

String _apError(http.Response res, String fallback) {
  final data = _apDecode(res);
  final detail = data['detail'];
  if (detail != null && detail.toString().trim().isNotEmpty) {
    return detail.toString();
  }
  return fallback;
}

class MutolaaAuthPage extends StatefulWidget {
  final String baseUrl;
  final Future<void> Function(String token, Map<String, dynamic> user)
      onAuthenticated;

  const MutolaaAuthPage({
    super.key,
    required this.baseUrl,
    required this.onAuthenticated,
  });

  @override
  State<MutolaaAuthPage> createState() => _MutolaaAuthPageState();
}

class _MutolaaAuthPageState extends State<MutolaaAuthPage> {
  // Kirish
  final _loginIdCtrl = TextEditingController();
  final _loginPwdCtrl = TextEditingController();
  bool _hideLoginPwd = true;
  bool _loginLoading = false;
  String _loginError = '';

  // Ro'yxatdan o'tish
  final _regNameCtrl = TextEditingController();
  final _regUserCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController(text: '+998');
  final _regTgCtrl = TextEditingController();
  final _regSecretCtrl = TextEditingController();
  final _regPwdCtrl = TextEditingController();
  final _regConfirmCtrl = TextEditingController();
  bool _hideRegPwd = true;
  bool _hideRegConfirm = true;
  bool _regLoading = false;
  String _regError = '';

  // Username jonli tekshiruv
  Timer? _userCheckTimer;
  bool _checkingUser = false;
  bool? _userAvailable;
  String _userCheckMsg = '';

  @override
  void dispose() {
    _userCheckTimer?.cancel();
    _loginIdCtrl.dispose();
    _loginPwdCtrl.dispose();
    _regNameCtrl.dispose();
    _regUserCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regTgCtrl.dispose();
    _regSecretCtrl.dispose();
    _regPwdCtrl.dispose();
    _regConfirmCtrl.dispose();
    super.dispose();
  }

  void _onUsernameChanged(String value) {
    _userCheckTimer?.cancel();
    final clean = value.trim().toLowerCase();
    if (clean.isEmpty) {
      setState(() {
        _checkingUser = false;
        _userAvailable = null;
        _userCheckMsg = '';
      });
      return;
    }
    if (!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(clean)) {
      setState(() {
        _checkingUser = false;
        _userAvailable = false;
        _userCheckMsg = '3–32 ta lotin harfi, raqam yoki "_" bo‘lsin';
      });
      return;
    }

    setState(() {
      _checkingUser = true;
      _userAvailable = null;
      _userCheckMsg = 'Tekshirilmoqda...';
    });

    _userCheckTimer = Timer(const Duration(milliseconds: 450), () async {
      try {
        final res = await http.get(
          Uri.parse(
              '${widget.baseUrl}/auth/check-username?username=${Uri.encodeComponent(clean)}'),
        );
        if (!mounted || _regUserCtrl.text.trim().toLowerCase() != clean) return;
        if (res.statusCode == 200) {
          final data = _apDecode(res);
          setState(() {
            _checkingUser = false;
            _userAvailable = data['available'] == true;
            _userCheckMsg = (data['message'] ?? '').toString();
          });
        } else {
          setState(() => _checkingUser = false);
        }
      } catch (_) {
        if (mounted) setState(() => _checkingUser = false);
      }
    });
  }

  int _passwordStrength(String pwd) {
    if (pwd.isEmpty) return 0;
    int score = 0;
    if (pwd.length >= 6) score++;
    if (pwd.length >= 8) score++;
    if (RegExp(r'[A-Z]').hasMatch(pwd) && RegExp(r'[a-z]').hasMatch(pwd)) {
      score++;
    }
    if (RegExp(r'[0-9]').hasMatch(pwd)) score++;
    if (RegExp(r'[!@#\$%\^&\*\(\)_\+\-=\[\]{};:,.<>?]').hasMatch(pwd)) score++;
    if (score <= 1) return 1; // Kuchsiz
    if (score <= 3) return 2; // O'rtacha
    return 3; // Kuchli
  }

  Future<void> _submitLogin() async {
    final id = _loginIdCtrl.text.trim();
    final pwd = _loginPwdCtrl.text;
    if (id.isEmpty || pwd.isEmpty) {
      setState(() => _loginError = 'Username (yoki telefon) va parolni kiriting.');
      return;
    }

    setState(() {
      _loginLoading = true;
      _loginError = '';
    });

    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'username': id, 'password': pwd}),
          )
          .timeout(const Duration(seconds: 10));
      final data = _apDecode(res);
      if (res.statusCode == 200) {
        final token = (data['token'] ?? '').toString();
        final user = data['user'] is Map
            ? Map<String, dynamic>.from(data['user'])
            : <String, dynamic>{};
        await widget.onAuthenticated(token, user);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text('Xush kelibsiz, ${user['full_name'] ?? id}!'),
          ),
        );
        Navigator.pop(context, true);
        return;
      }
      if (mounted) {
        setState(() {
          _loginError = _apError(res, 'Kirishda xatolik: ${res.statusCode}');
          _loginLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loginError = 'Serverga ulanib bo‘lmadi. Internet yoki serverni tekshiring.';
          _loginLoading = false;
        });
      }
    }
  }

  Future<void> _submitRegister() async {
    final fullName = _regNameCtrl.text.trim();
    final username = _regUserCtrl.text.trim().toLowerCase();
    final phone = _regPhoneCtrl.text.trim();
    final tg = _regTgCtrl.text.trim();
    final secret = _regSecretCtrl.text.trim();
    final pwd = _regPwdCtrl.text;
    final confirm = _regConfirmCtrl.text;

    if (fullName.length < 2) {
      setState(() => _regError = 'Ism-familiyangizni to‘liq kiriting.');
      return;
    }
    if (!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(username)) {
      setState(() => _regError =
          'Username 3–32 ta lotin harfi, raqam yoki "_" dan iborat bo‘lsin.');
      return;
    }
    if (_userAvailable == false) {
      setState(() => _regError = 'Bu username band. Boshqa nom tanlang.');
      return;
    }
    if (phone.replaceAll(RegExp(r'\D'), '').length < 9) {
      setState(() => _regError = 'To‘g‘ri telefon raqamingizni kiriting.');
      return;
    }
    if (secret.length < 3) {
      setState(() =>
          _regError = 'Maxfiy so‘z kamida 3 ta belgidan iborat bo‘lsin.');
      return;
    }
    if (pwd.length < 6) {
      setState(() => _regError = 'Parol kamida 6 ta belgidan iborat bo‘lsin.');
      return;
    }
    if (pwd != confirm) {
      setState(() => _regError = 'Parollar bir-biriga mos emas.');
      return;
    }

    setState(() {
      _regLoading = true;
      _regError = '';
    });

    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/auth/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username,
              'full_name': fullName,
              'phone': phone,
              'telegram_username': tg,
              'secret_word': secret,
              'password': pwd,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _apDecode(res);
      if (res.statusCode == 200) {
        final token = (data['token'] ?? '').toString();
        final user = data['user'] is Map
            ? Map<String, dynamic>.from(data['user'])
            : <String, dynamic>{};
        await widget.onAuthenticated(token, user);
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
          _regError =
              _apError(res, 'Ro‘yxatdan o‘tishda xatolik: ${res.statusCode}');
          _regLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _regError = 'Serverga ulanib bo‘lmadi. Internet yoki serverni tekshiring.';
          _regLoading = false;
        });
      }
    }
  }

  Future<void> _openForgotPassword() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(baseUrl: widget.baseUrl),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.green,
          content: Text('Parol yangilandi! Endi yangi parol bilan kiring.'),
        ),
      );
    }
  }

  Widget _buildBrandLogo() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Image.asset(
        'assets/logo.png',
        width: 72,
        height: 72,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [_apOrange, _apDeepOrange],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(Icons.menu_book_rounded,
              color: Colors.white, size: 40),
        ),
      ),
    );
  }

  Widget _gradientButton({
    required String label,
    required IconData icon,
    required bool loading,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: loading
              ? [Colors.grey.shade600, Colors.grey.shade700]
              : const [_apOrange, _apDeepOrange],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: loading
            ? null
            : [
                BoxShadow(
                  color: _apOrange.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: loading ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                else
                  Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStrengthBar() {
    final pwd = _regPwdCtrl.text;
    final level = _passwordStrength(pwd);
    if (level == 0) return const SizedBox.shrink();

    final color = level == 1
        ? Colors.red
        : level == 2
            ? Colors.amber
            : Colors.green;
    final label = level == 1
        ? 'Kuchsiz parol'
        : level == 2
            ? 'O‘rtacha parol'
            : 'Kuchli parol';

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: level / 3,
                minHeight: 6,
                color: color,
                backgroundColor: Colors.grey.withValues(alpha: 0.25),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(
                color: color, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mutolaaxona',
              style: TextStyle(fontWeight: FontWeight.bold)),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.login), text: 'Kirish'),
              Tab(icon: Icon(Icons.person_add), text: 'Ro‘yxatdan o‘tish'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // 1. KIRISH TABI
            ListView(
              padding: const EdgeInsets.all(22),
              children: [
                const SizedBox(height: 12),
                Center(child: _buildBrandLogo()),
                const SizedBox(height: 12),
                const Text(
                  'Xush kelibsiz!',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Username yoki telefon raqamingiz bilan kiring',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 13.5),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _loginIdCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Username yoki telefon raqam',
                    hintText: 'ali_99 yoki +998901234567',
                    prefixIcon: const Icon(Icons.person_outline),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _loginPwdCtrl,
                  obscureText: _hideLoginPwd,
                  onSubmitted: (_) => _loginLoading ? null : _submitLogin(),
                  decoration: InputDecoration(
                    labelText: 'Parol',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(_hideLoginPwd
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _hideLoginPwd = !_hideLoginPwd),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _openForgotPassword,
                    child: const Text('Parolni unutdingizmi?'),
                  ),
                ),
                if (_loginError.isNotEmpty) ...[
                  Text(_loginError,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                  const SizedBox(height: 10),
                ],
                _gradientButton(
                  label: _loginLoading ? 'Tekshirilmoqda...' : 'Kirish',
                  icon: Icons.login,
                  loading: _loginLoading,
                  onTap: _submitLogin,
                ),
              ],
            ),

            // 2. RO'YXATDAN O'TISH TABI
            ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Yangi akkaunt yaratish',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Turnirlarda qatnashish va progressni saqlash uchun',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _regNameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Ism va familiya *',
                    prefixIcon: const Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regUserCtrl,
                  textInputAction: TextInputAction.next,
                  onChanged: _onUsernameChanged,
                  decoration: InputDecoration(
                    labelText: 'Username *',
                    hintText: 'masalan: jasur_01',
                    prefixIcon: const Icon(Icons.alternate_email),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                    suffixIcon: _checkingUser
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : (_userAvailable == true
                            ? const Icon(Icons.check_circle,
                                color: Colors.green)
                            : (_userAvailable == false
                                ? const Icon(Icons.cancel, color: Colors.red)
                                : null)),
                  ),
                ),
                if (_userCheckMsg.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 6),
                    child: Text(
                      _userCheckMsg,
                      style: TextStyle(
                        fontSize: 12,
                        color: _userAvailable == true
                            ? Colors.green
                            : (_userAvailable == false
                                ? Colors.red
                                : Colors.grey),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Telefon raqam *',
                    hintText: '+998 90 123 45 67',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regTgCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Telegram username (ixtiyoriy)',
                    hintText: '@username',
                    prefixIcon: const Icon(Icons.send_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regSecretCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Maxfiy so‘z (parolni tiklash uchun) *',
                    hintText: 'Masalan: sevimli kitobingiz yoki shahar nomi',
                    prefixIcon: const Icon(Icons.key_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _regPwdCtrl,
                  obscureText: _hideRegPwd,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Parol (kamida 6 ta belgi) *',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(_hideRegPwd
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _hideRegPwd = !_hideRegPwd),
                    ),
                  ),
                ),
                _buildStrengthBar(),
                const SizedBox(height: 10),
                TextField(
                  controller: _regConfirmCtrl,
                  obscureText: _hideRegConfirm,
                  onSubmitted: (_) => _regLoading ? null : _submitRegister(),
                  decoration: InputDecoration(
                    labelText: 'Parolni qayta kiriting *',
                    prefixIcon: const Icon(Icons.lock_reset_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                    suffixIcon: IconButton(
                      icon: Icon(_hideRegConfirm
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () =>
                          setState(() => _hideRegConfirm = !_hideRegConfirm),
                    ),
                  ),
                ),
                if (_regError.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_regError,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                _gradientButton(
                  label:
                      _regLoading ? 'Yaratilmoqda...' : 'Ro‘yxatdan o‘tish',
                  icon: Icons.person_add,
                  loading: _regLoading,
                  onTap: _submitRegister,
                ),
                const SizedBox(height: 20),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ForgotPasswordDialog extends StatefulWidget {
  final String baseUrl;

  const _ForgotPasswordDialog({required this.baseUrl});

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  final _userCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController(text: '+998');
  final _secretCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  bool _busy = false;
  String _err = '';

  @override
  void dispose() {
    _userCtrl.dispose();
    _phoneCtrl.dispose();
    _secretCtrl.dispose();
    _newPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (_userCtrl.text.trim().isEmpty ||
        _phoneCtrl.text.trim().length < 9 ||
        _secretCtrl.text.trim().isEmpty) {
      setState(() => _err = 'Barcha maydonlarni to‘ldiring.');
      return;
    }
    if (_newPwdCtrl.text.length < 6) {
      setState(() => _err = 'Yangi parol kamida 6 ta belgi bo‘lsin.');
      return;
    }
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/auth/forgot-password'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': _userCtrl.text.trim(),
              'phone': _phoneCtrl.text.trim(),
              'secret_word': _secretCtrl.text.trim(),
              'new_password': _newPwdCtrl.text,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _busy = false;
          _err = _apError(res, 'Parolni tiklab bo‘lmadi.');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = 'Server bilan aloqa xatosi.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.lock_reset, color: _apOrange, size: 38),
      title: const Text('Parolni tiklash'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _userCtrl,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Username',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Ro‘yxatdan o‘tgan telefon raqam',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _secretCtrl,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Maxfiy so‘z',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _newPwdCtrl,
              obscureText: true,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Yangi parol (min 6 belgi)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_err.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_err, style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Bekor qilish'),
        ),
        FilledButton(
          onPressed: _busy ? null : _reset,
          child: Text(_busy ? 'Tekshirilmoqda...' : 'Tiklash'),
        ),
      ],
    );
  }
}
