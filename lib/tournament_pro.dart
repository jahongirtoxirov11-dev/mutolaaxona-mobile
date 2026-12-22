import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const Color _tpOrange = Color(0xFFFF8C42);
const Color _tpDeepOrange = Color(0xFFE65C1C);

Map<String, dynamic> _tpAsMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return {};
}

Map<String, dynamic> _tpDecodeJson(http.Response res) {
  try {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return {};
}

String _tpErrorDetail(http.Response res, String fallback) {
  final data = _tpDecodeJson(res);
  final detail = data['detail'];
  if (detail != null && detail.toString().trim().isNotEmpty) {
    return detail.toString();
  }
  return fallback;
}

int _tpAsInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

String _tpResolveUrl(String baseUrl, String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '';
  if (t.startsWith('http://') || t.startsWith('https://')) return t;
  return '$baseUrl${t.startsWith('/') ? t : '/$t'}';
}

String _tpInitials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

String _tpFormatCountdown(int totalSec) {
  final safe = totalSec < 0 ? 0 : totalSec;
  final days = safe ~/ 86400;
  final hours = (safe % 86400) ~/ 3600;
  final mins = (safe % 3600) ~/ 60;
  final secs = safe % 60;
  final hh = hours.toString().padLeft(2, '0');
  final mm = mins.toString().padLeft(2, '0');
  final ss = secs.toString().padLeft(2, '0');
  if (days > 0) return '${days}k $hh:$mm:$ss';
  if (hours > 0) return '$hh:$mm:$ss';
  return '$mm:$ss';
}

String _tpFormatSpent(int sec) {
  final safe = sec < 0 ? 0 : sec;
  final m = safe ~/ 60;
  final s = safe % 60;
  if (m > 0) return '$m daq $s son';
  return '$s son';
}

String _tpRankMedal(int rank) {
  if (rank == 1) return '🥇';
  if (rank == 2) return '🥈';
  if (rank == 3) return '🥉';
  return '#$rank';
}

Widget _tpAvatar({
  required String baseUrl,
  required String name,
  String avatarUrl = '',
  bool isPremium = false,
  double radius = 22,
}) {
  final fullUrl = _tpResolveUrl(baseUrl, avatarUrl);
  final Widget circle = CircleAvatar(
    radius: radius,
    backgroundColor: isPremium
        ? const Color(0xFF2D210B)
        : _tpOrange.withValues(alpha: 0.2),
    backgroundImage: fullUrl.isNotEmpty ? NetworkImage(fullUrl) : null,
    child: fullUrl.isEmpty
        ? Text(
            _tpInitials(name),
            style: TextStyle(
              fontSize: radius * 0.62,
              fontWeight: FontWeight.bold,
              color: isPremium ? const Color(0xFFFFD54F) : _tpOrange,
            ),
          )
        : null,
  );
  if (!isPremium) return circle;
  return Container(
    padding: const EdgeInsets.all(2.5),
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        colors: [Color(0xFFFFE082), Color(0xFFFFB300), Color(0xFFFF6F00)],
      ),
    ),
    child: circle,
  );
}

// ============================================================
// G'OLIB SOVRIN OLISH OYNASI (FAQAT TELEFON VA TELEGRAM)
// ============================================================
class _PrizeClaimDialog extends StatefulWidget {
  final String baseUrl;
  final int tournamentId;
  final String tournamentTitle;
  final int rank;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Map<String, dynamic>? existingClaim;

  const _PrizeClaimDialog({
    required this.baseUrl,
    required this.tournamentId,
    required this.tournamentTitle,
    required this.rank,
    required this.authHeaders,
    this.existingClaim,
  });

  @override
  State<_PrizeClaimDialog> createState() => _PrizeClaimDialogState();
}

class _PrizeClaimDialogState extends State<_PrizeClaimDialog> {
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _tgCtrl;
  late final TextEditingController _noteCtrl;
  bool _sending = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _phoneCtrl = TextEditingController(
      text: (widget.existingClaim?['phone'] ?? '+998').toString(),
    );
    _tgCtrl = TextEditingController(
      text: (widget.existingClaim?['telegram_username'] ?? '').toString(),
    );
    _noteCtrl = TextEditingController(
      text: (widget.existingClaim?['note'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _tgCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final phone = _phoneCtrl.text.trim();
    if (phone.length < 7) {
      setState(() => _error = 'To‘g‘ri telefon raqamingizni kiriting.');
      return;
    }
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      final res = await http.post(
        Uri.parse(
            '${widget.baseUrl}/tournaments/${widget.tournamentId}/claim-prize'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'phone': phone,
          'telegram_username': _tgCtrl.text.trim(),
          'note': _noteCtrl.text.trim(),
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        Navigator.pop(context, true);
      } else {
        setState(() {
          _sending = false;
          _error = _tpErrorDetail(res, 'Yuborishda xatolik: ${res.statusCode}');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Server bilan aloqa xatosi.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.emoji_events, color: Colors.amber, size: 42),
      title: Text('${_tpRankMedal(widget.rank)} Sovrinni olish'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tabriklaymiz! "${widget.tournamentTitle}" turnirida ${widget.rank}-o‘rinni egalladingiz.\n\nSovrinni topshirish uchun aloqa ma’lumotlaringizni qoldiring (karta raqam kiritish shart emas):',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              enabled: !_sending,
              decoration: const InputDecoration(
                labelText: 'Telefon raqamingiz',
                hintText: '+998 90 123 45 67',
                prefixIcon: Icon(Icons.phone_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _tgCtrl,
              enabled: !_sending,
              decoration: const InputDecoration(
                labelText: 'Telegram username',
                hintText: '@username',
                prefixIcon: Icon(Icons.send_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              enabled: !_sending,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Izoh (ixtiyoriy)',
                hintText: 'Masalan: qaysi vaqtda bog‘lanish qulay',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('Bekor qilish'),
        ),
        FilledButton.icon(
          onPressed: _sending ? null : _submit,
          icon: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check, size: 18),
          label: Text(_sending ? 'Yuborilmoqda...' : 'Yuborish'),
        ),
      ],
    );
  }
}

// ============================================================
// 1. ASOSIY PRO TURNIR VA UMUMIY REYTING SAHIFASI
// ============================================================
class ProTournamentPage extends StatefulWidget {
  final String baseUrl;
  final bool Function() isLoggedIn;
  final bool Function() isPremium;
  final bool Function()? isAdmin;
  final int? Function() currentUserId;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<bool> Function(BuildContext context) onRequireAuth;
  final Future<void> Function(BuildContext context) onOpenPremium;
  final Future<void> Function() onRefreshMe;
  final VoidCallback onSessionExpired;

  const ProTournamentPage({
    super.key,
    required this.baseUrl,
    required this.isLoggedIn,
    required this.isPremium,
    this.isAdmin,
    required this.currentUserId,
    required this.authHeaders,
    required this.onRequireAuth,
    required this.onOpenPremium,
    required this.onRefreshMe,
    required this.onSessionExpired,
  });

  @override
  State<ProTournamentPage> createState() => _ProTournamentPageState();
}

class _ProTournamentPageState extends State<ProTournamentPage> {
  List<dynamic> _tournaments = [];
  List<dynamic> _globalLeaderboard = [];
  bool _loading = true;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadData();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _tournaments.isEmpty) return;
      bool needReload = false;
      setState(() {
        for (var i = 0; i < _tournaments.length; i++) {
          final t = _tpAsMap(_tournaments[i]);
          final phase = (t['phase'] ?? '').toString();
          if (phase == 'upcoming') {
            final left = _tpAsInt(t['seconds_to_start']) - 1;
            t['seconds_to_start'] = left < 0 ? 0 : left;
            if (left == 0) needReload = true;
          } else if (phase == 'live') {
            final left = _tpAsInt(t['seconds_to_end']) - 1;
            t['seconds_to_end'] = left < 0 ? 0 : left;
            if (left == 0) needReload = true;
          }
          _tournaments[i] = t;
        }
      });
      if (needReload) _loadData();
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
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

  Future<void> _loadData() async {
    if (mounted) setState(() => _loading = true);
    try {
      final tRes = await http.get(
        Uri.parse('${widget.baseUrl}/tournaments'),
        headers: widget.authHeaders(),
      );
      final lRes = await http.get(
        Uri.parse('${widget.baseUrl}/tournament/leaderboard'),
      );
      if (tRes.statusCode == 200) {
        _tournaments =
            List<dynamic>.from(_tpDecodeJson(tRes)['tournaments'] ?? []);
      }
      if (lRes.statusCode == 200) {
        _globalLeaderboard =
            List<dynamic>.from(_tpDecodeJson(lRes)['leaderboard'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _showVipDialog(String title) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.workspace_premium,
            color: Colors.amber, size: 42),
        title: const Text('VIP Turnir'),
        content: Text(
          '"$title" faqat Premium a’zolar uchun ochiq. Obuna olib VIP turnirlarda qatnashing va katta sovrinlarni yutib oling!',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Yopish'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onOpenPremium(context).then((_) => _loadData());
            },
            icon: const Icon(Icons.workspace_premium, size: 18),
            label: const Text('Premium olish'),
          ),
        ],
      ),
    );
  }

  Future<void> _register(Map<String, dynamic> t) async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
      await _loadData();
    }
    if (t['is_vip'] == true && !widget.isPremium()) {
      _showVipDialog((t['title'] ?? 'VIP Turnir').toString());
      return;
    }
    final id = _tpAsInt(t['id']);
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/tournaments/$id/register'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _showMsg('Turnirga muvaffaqiyatli ro‘yxatdan o‘tdingiz!');
        await _loadData();
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        _showMsg(_tpErrorDetail(res, 'Ro‘yxatdan o‘tishda xatolik'),
            isError: true);
      }
    } catch (_) {
      _showMsg('Server bilan aloqa xatosi.', isError: true);
    }
  }

  Future<void> _startExam(Map<String, dynamic> t) async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
      await _loadData();
    }
    if (t['is_vip'] == true && !widget.isPremium()) {
      _showVipDialog((t['title'] ?? 'VIP Turnir').toString());
      return;
    }
    if (_tpAsInt(t['questions_count']) == 0) {
      _showMsg('Bu turnirga hali savollar qo‘shilmagan.', isError: true);
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TournamentExamPage(
          baseUrl: widget.baseUrl,
          tournamentId: _tpAsInt(t['id']),
          title: (t['title'] ?? 'Turnir').toString(),
          authHeaders: widget.authHeaders,
          onRefreshMe: widget.onRefreshMe,
          onSessionExpired: widget.onSessionExpired,
          currentUserId: widget.currentUserId,
          isAdmin: widget.isAdmin,
        ),
      ),
    );
    await _loadData();
  }

  Future<void> _openClaimDialog(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _PrizeClaimDialog(
        baseUrl: widget.baseUrl,
        tournamentId: _tpAsInt(t['id']),
        tournamentTitle: (t['title'] ?? 'Turnir').toString(),
        rank: _tpAsInt(t['my_rank'], 1),
        authHeaders: widget.authHeaders,
      ),
    );
    if (ok == true) {
      _showMsg('Ma’lumotlaringiz yuborildi! Admin tez orada bog‘lanadi.');
      await _loadData();
    }
  }

  void _openLeaderboard(Map<String, dynamic> t) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TournamentLeaderboardPage(
          baseUrl: widget.baseUrl,
          tournamentId: _tpAsInt(t['id']),
          title: (t['title'] ?? 'Turnir').toString(),
          currentUserId: widget.currentUserId,
          isAdmin: widget.isAdmin,
          authHeaders: widget.authHeaders,
        ),
      ),
    );
  }

  void _openMyResult(Map<String, dynamic> t) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TournamentResultPage(
          baseUrl: widget.baseUrl,
          tournamentId: _tpAsInt(t['id']),
          title: (t['title'] ?? 'Turnir').toString(),
          authHeaders: widget.authHeaders,
          currentUserId: widget.currentUserId,
          isAdmin: widget.isAdmin,
        ),
      ),
    ).then((_) => _loadData());
  }

  Widget _buildPhaseBadge(String phase) {
    Color color;
    String label;
    IconData icon;
    if (phase == 'live') {
      color = Colors.green;
      label = 'JONLI';
      icon = Icons.sensors;
    } else if (phase == 'upcoming') {
      color = Colors.amber;
      label = 'KUTILMOQDA';
      icon = Icons.schedule;
    } else {
      color = Colors.grey;
      label = 'YAKUNLANGAN';
      icon = Icons.flag;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTournamentCard(Map<String, dynamic> t) {
    final title = (t['title'] ?? 'Turnir').toString();
    final booksInfo = (t['books_info'] ?? '').toString();
    final prize = (t['prize'] ?? '').toString();
    final desc = (t['description'] ?? '').toString();
    final phase = (t['phase'] ?? 'live').toString();
    final isVip = t['is_vip'] == true;
    final durationMin = _tpAsInt(t['duration_min'], 15);
    final qCount = _tpAsInt(t['questions_count']);
    final pCount = _tpAsInt(t['participants_count']);
    final isRegistered = t['is_registered'] == true;
    final attemptStatus = t['attempt_status']?.toString();
    final myRank = _tpAsInt(t['my_rank']);
    final claimStatus = t['my_claim_status']?.toString();
    final secToStart = _tpAsInt(t['seconds_to_start']);
    final secToEnd = _tpAsInt(t['seconds_to_end']);
    final isTop3 = attemptStatus == 'finished' && myRank >= 1 && myRank <= 3;
    final canClaimPrize = isTop3 && phase == 'ended';

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isVip
              ? Colors.amber.withValues(alpha: 0.65)
              : (phase == 'live'
                  ? _tpOrange.withValues(alpha: 0.5)
                  : Colors.grey.withValues(alpha: 0.2)),
          width: isVip || phase == 'live' ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _buildPhaseBadge(phase),
                const SizedBox(width: 8),
                if (isVip)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                            size: 13, color: Colors.black),
                        SizedBox(width: 3),
                        Text(
                          'VIP',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.blueAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'BEPUL',
                      style: TextStyle(
                        color: Colors.blueAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                const Spacer(),
                if (phase == 'upcoming' && secToStart > 0)
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined,
                          size: 15, color: Colors.amber),
                      const SizedBox(width: 4),
                      Text(
                        _tpFormatCountdown(secToStart),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.amber,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  )
                else if (phase == 'live' && secToEnd > 0)
                  Row(
                    children: [
                      const Icon(Icons.timer, size: 15, color: _tpOrange),
                      const SizedBox(width: 4),
                      Text(
                        _tpFormatCountdown(secToEnd),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _tpOrange,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            if (booksInfo.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Kitoblar: $booksInfo',
                  style: TextStyle(color: Colors.grey.shade400, fontSize: 13.5)),
            ],
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(desc,
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5)),
            ],
            if (prize.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.emoji_events,
                        color: Colors.amber, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sovrin: $prize',
                        style: const TextStyle(
                          color: Colors.amber,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.quiz_outlined, size: 15),
                  label: Text('$qCount savol',
                      style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  avatar: const Icon(Icons.timer_outlined, size: 15),
                  label: Text('$durationMin daq',
                      style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  avatar: const Icon(Icons.people_outline, size: 15),
                  label: Text('$pCount ishtirokchi',
                      style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Boshlanish: ${t['start_time'] ?? '-'}  •  Tugash: ${t['end_time'] ?? '-'}',
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
            ),
            if (attemptStatus == 'finished') ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: Colors.green.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Colors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Natijangiz: ${_tpAsInt(t['my_score'])}/${_tpAsInt(t['my_total'])} • ${_tpRankMedal(myRank)} $myRank-o‘rin • ${_tpFormatSpent(_tpAsInt(t['my_time_sec']))}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isTop3 && !canClaimPrize) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.hourglass_bottom,
                        color: Colors.amber, size: 18),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Hozircha Top-3 dasiz! Sovrinni olish turnir yakunlangach ochiladi.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.amber,
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (canClaimPrize) ...[
              const SizedBox(height: 10),
              if (claimStatus == 'delivered')
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.verified, color: Colors.amber, size: 18),
                      SizedBox(width: 6),
                      Text('Sovrin topshirildi ✅',
                          style: TextStyle(
                              color: Colors.amber,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                )
              else if (claimStatus == 'pending')
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blueAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.hourglass_top,
                          color: Colors.blueAccent, size: 18),
                      SizedBox(width: 6),
                      Text('Sovrin so‘rovi yuborildi (Admin bog‘lanadi)',
                          style: TextStyle(
                              color: Colors.blueAccent,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5)),
                    ],
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => _openClaimDialog(t),
                    icon: const Icon(Icons.card_giftcard),
                    label: Text(
                        '🏆 Sovrinni olish (${_tpRankMedal(myRank)} $myRank-o‘rin)'),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (attemptStatus == 'finished')
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _openMyResult(t),
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: const Text('Tahlil'),
                    ),
                  )
                else if (phase == 'upcoming')
                  Expanded(
                    child: isRegistered
                        ? OutlinedButton.icon(
                            onPressed: null,
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Ro‘yxatdan o‘tgansiz'),
                          )
                        : FilledButton.icon(
                            onPressed: () => _register(t),
                            icon: const Icon(Icons.how_to_reg, size: 18),
                            label: const Text('Qatnashish'),
                          ),
                  )
                else if (phase == 'live')
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_tpOrange, _tpDeepOrange],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _startExam(t),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.play_arrow_rounded,
                                    color: Colors.white),
                                const SizedBox(width: 6),
                                Text(
                                  attemptStatus == 'in_progress'
                                      ? 'Davom ettirish'
                                      : 'Boshlash',
                                  style: const TextStyle(
                                    color: Colors.white,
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
                if (attemptStatus == 'finished' || phase != 'ended')
                  const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openLeaderboard(t),
                    icon: const Icon(Icons.emoji_events_outlined, size: 18),
                    label: const Text('Shohsupa'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.currentUserId();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pro Turnirlar',
              style: TextStyle(fontWeight: FontWeight.bold)),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loadData),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.emoji_events), text: 'Turnirlar'),
              Tab(icon: Icon(Icons.leaderboard), text: 'Umumiy reyting'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _tournaments.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Hozircha faol turnir yo‘q.\nTez orada yangi turnirlar e’lon qilinadi!',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadData,
                          child: ListView.builder(
                            padding: const EdgeInsets.all(14),
                            itemCount: _tournaments.length,
                            itemBuilder: (_, i) =>
                                _buildTournamentCard(_tpAsMap(_tournaments[i])),
                          ),
                        ),
                  _globalLeaderboard.isEmpty
                      ? const Center(child: Text('Reyting hali bo‘sh'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _globalLeaderboard.length,
                          itemBuilder: (_, index) {
                            final u = _tpAsMap(_globalLeaderboard[index]);
                            final isMe =
                                myId != null && _tpAsInt(u['id']) == myId;
                            final uStreak = _tpAsInt(u['streak_days']);
                            final uPremium = u['is_premium'] == true;
                            return Card(
                              shape: isMe
                                  ? RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      side: const BorderSide(
                                          color: _tpOrange, width: 1.5),
                                    )
                                  : (uPremium
                                      ? RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          side: BorderSide(
                                              color: Colors.amber
                                                  .withValues(alpha: 0.45)),
                                        )
                                      : null),
                              child: ListTile(
                                leading: Stack(
                                  alignment: Alignment.bottomRight,
                                  children: [
                                    _tpAvatar(
                                      baseUrl: widget.baseUrl,
                                      name: (u['full_name'] ??
                                              u['username'] ??
                                              '?')
                                          .toString(),
                                      avatarUrl:
                                          (u['avatar_url'] ?? '').toString(),
                                      isPremium: uPremium,
                                      radius: 21,
                                    ),
                                    CircleAvatar(
                                      radius: 9,
                                      backgroundColor: index == 0
                                          ? Colors.amber
                                          : _tpOrange.withValues(alpha: 0.85),
                                      child: Text('${index + 1}',
                                          style: const TextStyle(
                                              color: Colors.black,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                                title: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '${u['full_name'] ?? u['username']}${isMe ? ' (Siz)' : ''}',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontWeight: isMe
                                                ? FontWeight.bold
                                                : FontWeight.normal),
                                      ),
                                    ),
                                    if (uPremium) ...[
                                      const SizedBox(width: 4),
                                      const Icon(Icons.verified,
                                          color: Colors.amber, size: 16),
                                    ],
                                  ],
                                ),
                                subtitle: Text(
                                    '${_tpAsInt(u['books_finished'])} ta kitob${uStreak > 0 ? ' • 🔥 $uStreak kun' : ''}'),
                                trailing: Text('${u['points']} ball',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16)),
                              ),
                            );
                          },
                        ),
                ],
              ),
      ),
    );
  }
}

// ============================================================
// 2. TURNIR TEST YECHISH EKRANI (TAYMER + NAVIGATSIYA)
// ============================================================
class TournamentExamPage extends StatefulWidget {
  final String baseUrl;
  final int tournamentId;
  final String title;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<void> Function() onRefreshMe;
  final VoidCallback onSessionExpired;
  final int? Function() currentUserId;
  final bool Function()? isAdmin;

  const TournamentExamPage({
    super.key,
    required this.baseUrl,
    required this.tournamentId,
    required this.title,
    required this.authHeaders,
    required this.onRefreshMe,
    required this.onSessionExpired,
    required this.currentUserId,
    this.isAdmin,
  });

  @override
  State<TournamentExamPage> createState() => _TournamentExamPageState();
}

class _TournamentExamPageState extends State<TournamentExamPage> {
  bool _loading = true;
  bool _submitting = false;
  String _error = '';
  List<dynamic> _questions = [];
  int _currentIndex = 0;
  int _remainingSec = 0;
  final Map<int, String> _answers = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTournament();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _startTournament() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/tournaments/${widget.tournamentId}/start'),
        headers: widget.authHeaders(),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = _tpDecodeJson(res);
        setState(() {
          _questions = List<dynamic>.from(data['questions'] ?? []);
          _remainingSec = _tpAsInt(data['remaining_sec'], 60);
          _loading = false;
        });
        _startTimer();
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        setState(() {
          _error = _tpErrorDetail(res, 'Turnirni boshlab bo‘lmadi.');
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Server bilan aloqa xatosi.';
          _loading = false;
        });
      }
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remainingSec <= 1) {
        t.cancel();
        setState(() => _remainingSec = 0);
        _submit(auto: true);
      } else {
        setState(() => _remainingSec -= 1);
      }
    });
  }

  Future<void> _confirmAndSubmit() async {
    final unanswered = _questions.length - _answers.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turnirni yakunlash'),
        content: Text(
          unanswered > 0
              ? 'Hali $unanswered ta savolga javob belgilanmagan. Shunda ham yakunlaysizmi?'
              : 'Barcha savollarga javob belgilandingiz. Natijani yuborasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Qaytish'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ha, yakunlash'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _submit();
    }
  }

  Future<void> _submit({bool auto = false}) async {
    if (_submitting) return;
    _timer?.cancel();
    setState(() => _submitting = true);

    final payload = <String, String>{};
    _answers.forEach((k, v) => payload['$k'] = v);

    try {
      final res = await http.post(
        Uri.parse(
            '${widget.baseUrl}/tournaments/${widget.tournamentId}/submit'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({'answers': payload}),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = _tpDecodeJson(res);
        await widget.onRefreshMe();
        if (!mounted) return;
        if (auto) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.orange,
              content: Text('Vaqt tugadi — javoblaringiz avtomatik yuborildi!'),
            ),
          );
        }
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => TournamentResultPage(
              baseUrl: widget.baseUrl,
              tournamentId: widget.tournamentId,
              title: widget.title,
              authHeaders: widget.authHeaders,
              currentUserId: widget.currentUserId,
              isAdmin: widget.isAdmin,
              initialResult: data,
            ),
          ),
        );
      } else {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_tpErrorDetail(res, 'Yuborishda xatolik')),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Server bilan aloqa xatosi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lowTime = _remainingSec <= 60;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (!_loading && _error.isEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: (lowTime ? Colors.red : _tpOrange)
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                    border:
                        Border.all(color: lowTime ? Colors.red : _tpOrange),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.timer,
                          size: 16, color: lowTime ? Colors.red : _tpOrange),
                      const SizedBox(width: 4),
                      Text(
                        _tpFormatCountdown(_remainingSec),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: lowTime ? Colors.red : _tpOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline,
                            size: 56, color: Colors.red),
                        const SizedBox(height: 12),
                        Text(_error, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Orqaga'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    SizedBox(
                      height: 54,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        itemCount: _questions.length,
                        itemBuilder: (_, idx) {
                          final qId = _tpAsInt(_tpAsMap(_questions[idx])['id']);
                          final isCurrent = idx == _currentIndex;
                          final isAnswered = _answers.containsKey(qId);
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setState(() => _currentIndex = idx),
                              child: Container(
                                width: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isCurrent
                                      ? _tpOrange
                                      : (isAnswered
                                          ? Colors.green.withValues(alpha: 0.25)
                                          : Colors.grey.withValues(alpha: 0.15)),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isCurrent
                                        ? _tpOrange
                                        : (isAnswered
                                            ? Colors.green
                                            : Colors.grey
                                                .withValues(alpha: 0.4)),
                                  ),
                                ),
                                child: Text(
                                  '${idx + 1}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isCurrent ? Colors.white : null,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    LinearProgressIndicator(
                      value: _questions.isEmpty
                          ? 0
                          : _answers.length / _questions.length,
                      color: _tpOrange,
                      backgroundColor: Colors.grey.withValues(alpha: 0.2),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: _buildCurrentQuestion(),
                      ),
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: _currentIndex > 0
                                  ? () => setState(() => _currentIndex--)
                                  : null,
                              icon: const Icon(Icons.chevron_left),
                              label: const Text('Oldingi'),
                            ),
                            const Spacer(),
                            if (_currentIndex < _questions.length - 1)
                              FilledButton.icon(
                                onPressed: () =>
                                    setState(() => _currentIndex++),
                                icon: const Icon(Icons.chevron_right),
                                label: const Text('Keyingi'),
                              )
                            else
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.green),
                                onPressed:
                                    _submitting ? null : _confirmAndSubmit,
                                icon: const Icon(Icons.check_circle),
                                label: Text(_submitting
                                    ? 'Yuborilmoqda...'
                                    : 'Yakunlash'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildCurrentQuestion() {
    final q = _tpAsMap(_questions[_currentIndex]);
    final qId = _tpAsInt(q['id']);
    final chosen = _answers[qId];

    final options = {
      'A': q['option_a'],
      'B': q['option_b'],
      'C': q['option_c'],
      'D': q['option_d'],
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Savol ${_currentIndex + 1} / ${_questions.length}',
          style: const TextStyle(
              color: _tpOrange, fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Text(
          (q['question'] ?? '').toString(),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 18),
        for (final entry in options.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _answers[qId] = entry.key),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: chosen == entry.key
                      ? _tpOrange.withValues(alpha: 0.18)
                      : null,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: chosen == entry.key
                        ? _tpOrange
                        : Colors.grey.withValues(alpha: 0.4),
                    width: chosen == entry.key ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: chosen == entry.key
                          ? _tpOrange
                          : Colors.grey.withValues(alpha: 0.25),
                      child: Text(
                        entry.key,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: chosen == entry.key ? Colors.white : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        (entry.value ?? '').toString(),
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ============================================================
// 3. NATIJA, XATOLAR TAHLILI VA SOVRIN OLISH SAHIFASI
// ============================================================
class TournamentResultPage extends StatefulWidget {
  final String baseUrl;
  final int tournamentId;
  final String title;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final int? Function() currentUserId;
  final bool Function()? isAdmin;
  final Map<String, dynamic>? initialResult;

  const TournamentResultPage({
    super.key,
    required this.baseUrl,
    required this.tournamentId,
    required this.title,
    required this.authHeaders,
    required this.currentUserId,
    this.isAdmin,
    this.initialResult,
  });

  @override
  State<TournamentResultPage> createState() => _TournamentResultPageState();
}

class _TournamentResultPageState extends State<TournamentResultPage> {
  Map<String, dynamic>? _result;
  Map<String, dynamic>? _claim;
  String _phase = 'live';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialResult != null) {
      _result = widget.initialResult;
      _loading = false;
      _loadClaim();
    } else {
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    try {
      final res = await http.get(
        Uri.parse(
            '${widget.baseUrl}/tournaments/${widget.tournamentId}/my-result'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _result = _tpDecodeJson(res);
      }
    } catch (_) {}
    await _loadClaim();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadClaim() async {
    try {
      final res = await http.get(
        Uri.parse(
            '${widget.baseUrl}/tournaments/${widget.tournamentId}/my-claim'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _tpDecodeJson(res);
        if (mounted) {
          setState(() {
            _phase = (data['phase'] ?? 'live').toString();
            _claim = data['claim'] is Map ? _tpAsMap(data['claim']) : null;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _openClaim(int rank) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _PrizeClaimDialog(
        baseUrl: widget.baseUrl,
        tournamentId: widget.tournamentId,
        tournamentTitle: widget.title,
        rank: rank,
        authHeaders: widget.authHeaders,
        existingClaim: _claim,
      ),
    );
    if (ok == true) {
      await _loadClaim();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Ma’lumotlaringiz yuborildi! Admin tez orada bog‘lanadi.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result ?? {};
    final score = _tpAsInt(res['score']);
    final total = _tpAsInt(res['total']);
    final percent = _tpAsInt(res['percent']);
    final rank = _tpAsInt(res['rank']);
    final spent = _tpAsInt(res['time_spent_sec']);
    final points = _tpAsInt(res['points_earned']);
    final review = List<dynamic>.from(res['review'] ?? []);
    final isTop3 = rank >= 1 && rank <= 3;
    final isEnded = _phase == 'ended';
    final claimStatus = _claim?['status']?.toString();

    return Scaffold(
      appBar: AppBar(title: Text('${widget.title} — Natija')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _result == null
              ? const Center(child: Text('Natija topilmadi.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_tpDeepOrange, _tpOrange],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.emoji_events,
                              color: Colors.white, size: 52),
                          const SizedBox(height: 8),
                          Text(
                            '$score / $total ($percent%)',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'O‘rin: ${_tpRankMedal(rank)} #$rank  •  Vaqt: ${_tpFormatSpent(spent)}  •  +$points ball',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: _tpDeepOrange,
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => TournamentLeaderboardPage(
                                    baseUrl: widget.baseUrl,
                                    tournamentId: widget.tournamentId,
                                    title: widget.title,
                                    currentUserId: widget.currentUserId,
                                    isAdmin: widget.isAdmin,
                                    authHeaders: widget.authHeaders,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.leaderboard),
                            label: const Text('Shohsupa va reytingni ko‘rish'),
                          ),
                        ],
                      ),
                    ),
                    if (isTop3) ...[
                      const SizedBox(height: 14),
                      Card(
                        color: Colors.amber.withValues(alpha: 0.14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                              color: Colors.amber.withValues(alpha: 0.6)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Text(
                                claimStatus == 'delivered'
                                    ? 'Sovriningiz topshirildi ✅'
                                    : (claimStatus == 'pending'
                                        ? 'Sovrin so‘rovi yuborilgan'
                                        : (isEnded
                                            ? 'Tabriklaymiz! Siz Top-3 g‘olibisiz!'
                                            : 'Hozircha Top-3 dasiz!')),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: Colors.amber),
                              ),
                              const SizedBox(height: 6),
                              if (claimStatus == 'delivered')
                                Text(
                                  (_claim?['admin_note'] ??
                                          'Admin sovrinni topshirilgan deb belgiladi.')
                                      .toString(),
                                  textAlign: TextAlign.center,
                                )
                              else if (claimStatus == 'pending') ...[
                                Text(
                                  'Telefon: ${_claim?['phone'] ?? '-'}${(_claim?['telegram_username'] ?? '').toString().isNotEmpty ? ' • ${_claim?['telegram_username']}' : ''}',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => _openClaim(rank),
                                  icon: const Icon(Icons.edit, size: 16),
                                  label: const Text('Ma’lumotni yangilash'),
                                ),
                              ] else if (!isEnded) ...[
                                const Text(
                                  'Sovrinni olish tugmasi turnir vaqti to‘liq tugagach ochiladi.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13),
                                ),
                              ] else ...[
                                const Text(
                                  'Sovrinni olish uchun telefon raqamingiz va Telegram username’ingizni yuboring.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13),
                                ),
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.amber,
                                    foregroundColor: Colors.black,
                                  ),
                                  onPressed: () => _openClaim(rank),
                                  icon: const Icon(Icons.card_giftcard),
                                  label: const Text('🏆 Sovrinni olish'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    const Text(
                      'Savollar tahlili',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    ...List.generate(review.length, (i) {
                      final r = _tpAsMap(review[i]);
                      final isCorrect = r['is_correct'] == true;
                      final selected = (r['selected'] ?? '').toString();
                      final correct = (r['correct_option'] ?? '').toString();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: (isCorrect ? Colors.green : Colors.red)
                                .withValues(alpha: 0.5),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    isCorrect
                                        ? Icons.check_circle
                                        : Icons.cancel,
                                    color:
                                        isCorrect ? Colors.green : Colors.red,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${i + 1}. ${r['question'] ?? ''}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                selected.isEmpty
                                    ? 'Sizning javobingiz: Belgilanmagan'
                                    : 'Sizning javobingiz: $selected',
                                style: TextStyle(
                                  color: isCorrect ? Colors.green : Colors.red,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (!isCorrect)
                                Text(
                                  'To‘g‘ri javob: $correct) ${r['option_${correct.toLowerCase()}'] ?? ''}',
                                  style: const TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
    );
  }
}

// ============================================================
// 4. TURNIR SHOHSUPASI (PODIUM) + ADMIN 1-TUGMALI PREMIUM BERISH
// ============================================================
class TournamentLeaderboardPage extends StatefulWidget {
  final String baseUrl;
  final int tournamentId;
  final String title;
  final int? Function() currentUserId;
  final bool Function()? isAdmin;
  final Map<String, String> Function({bool jsonContent})? authHeaders;

  const TournamentLeaderboardPage({
    super.key,
    required this.baseUrl,
    required this.tournamentId,
    required this.title,
    required this.currentUserId,
    this.isAdmin,
    this.authHeaders,
  });

  @override
  State<TournamentLeaderboardPage> createState() =>
      _TournamentLeaderboardPageState();
}

class _TournamentLeaderboardPageState extends State<TournamentLeaderboardPage> {
  bool _loading = true;
  String _prize = '';
  List<dynamic> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse(
            '${widget.baseUrl}/tournaments/${widget.tournamentId}/leaderboard'),
      );
      if (res.statusCode == 200) {
        final data = _tpDecodeJson(res);
        _prize = (data['prize'] ?? '').toString();
        _rows = List<dynamic>.from(data['leaderboard'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _grantPremiumToUser(Map<String, dynamic> u) async {
    final daysCtrl = TextEditingController(text: '30');
    final days = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.workspace_premium,
            color: Colors.amber, size: 38),
        title: const Text('Premium sovrin berish'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
                '${u['full_name'] ?? u['username']} akkauntiga necha kunlik Premium yoqilsin?'),
            const SizedBox(height: 12),
            TextField(
              controller: daysCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Kunlar soni',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Bekor qilish'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, int.tryParse(daysCtrl.text.trim()) ?? 30),
            child: const Text('Yoqish'),
          ),
        ],
      ),
    );
    daysCtrl.dispose();
    if (days == null || widget.authHeaders == null) return;

    try {
      final res = await http.post(
        Uri.parse(
            '${widget.baseUrl}/admin/users/${_tpAsInt(u['id'])}/grant-premium'),
        headers: widget.authHeaders!(jsonContent: true),
        body: jsonEncode({'days': days}),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text(
                '${u['full_name'] ?? u['username']} uchun $days kunlik Premium yoqildi!'),
          ),
        );
        await _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_tpErrorDetail(res, 'Xatolik')),
          ),
        );
      }
    } catch (_) {}
  }

  Widget _podiumItem(Map<String, dynamic> u, int place, double height) {
    final medal = _tpRankMedal(place);
    final color = place == 1
        ? Colors.amber
        : place == 2
            ? Colors.blueGrey.shade300
            : const Color(0xFFCD7F32);
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _tpAvatar(
            baseUrl: widget.baseUrl,
            name: (u['full_name'] ?? u['username'] ?? '?').toString(),
            avatarUrl: (u['avatar_url'] ?? '').toString(),
            isPremium: u['is_premium'] == true,
            radius: place == 1 ? 30 : 24,
          ),
          const SizedBox(height: 6),
          Text(
            (u['full_name'] ?? u['username'] ?? '').toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          ),
          Text(
            '${_tpAsInt(u['score'])}/${_tpAsInt(u['total'])}',
            style: TextStyle(
                color: color, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          Text(
            _tpFormatSpent(_tpAsInt(u['time_spent_sec'])),
            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
          ),
          const SizedBox(height: 6),
          Container(
            height: height,
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.22),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border.all(color: color.withValues(alpha: 0.7)),
            ),
            alignment: Alignment.center,
            child: Text(medal, style: const TextStyle(fontSize: 28)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.currentUserId();
    final adminMode =
        widget.isAdmin?.call() == true && widget.authHeaders != null;

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.title} — Shohsupa'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Hali hech kim turnirni yakunlamagan.\nBirinchi bo‘lib qatnashing!',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (_prize.isNotEmpty)
                      Card(
                        color: Colors.amber.withValues(alpha: 0.14),
                        child: ListTile(
                          leading: const Icon(Icons.emoji_events,
                              color: Colors.amber),
                          title: Text('Sovrin: $_prize',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'Ball teng bo‘lsa, tezroq yechgan ishtirokchi g‘olib bo‘ladi'),
                        ),
                      ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 225,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (_rows.length >= 2)
                            _podiumItem(_tpAsMap(_rows[1]), 2, 76)
                          else
                            const Expanded(child: SizedBox()),
                          _podiumItem(_tpAsMap(_rows[0]), 1, 102),
                          if (_rows.length >= 3)
                            _podiumItem(_tpAsMap(_rows[2]), 3, 58)
                          else
                            const Expanded(child: SizedBox()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('Barcha natijalar',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    ..._rows.map((item) {
                      final u = _tpAsMap(item);
                      final rank = _tpAsInt(u['rank']);
                      final isMe = myId != null && _tpAsInt(u['id']) == myId;
                      final uPremium = u['is_premium'] == true;
                      return Card(
                        shape: isMe
                            ? RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: const BorderSide(
                                    color: _tpOrange, width: 1.5),
                              )
                            : null,
                        child: ListTile(
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 26,
                                child: Text(
                                  '#$rank',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              _tpAvatar(
                                baseUrl: widget.baseUrl,
                                name: (u['full_name'] ?? u['username'] ?? '?')
                                    .toString(),
                                avatarUrl: (u['avatar_url'] ?? '').toString(),
                                isPremium: uPremium,
                                radius: 19,
                              ),
                            ],
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${u['full_name'] ?? u['username']}${isMe ? ' (Siz)' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontWeight: isMe
                                          ? FontWeight.bold
                                          : FontWeight.normal),
                                ),
                              ),
                              if (uPremium) ...[
                                const SizedBox(width: 4),
                                const Icon(Icons.verified,
                                    color: Colors.amber, size: 15),
                              ],
                            ],
                          ),
                          subtitle: Text(
                              'Vaqt: ${_tpFormatSpent(_tpAsInt(u['time_spent_sec']))}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${_tpAsInt(u['score'])}/${_tpAsInt(u['total'])}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: _tpOrange,
                                ),
                              ),
                              if (adminMode)
                                IconButton(
                                  tooltip: 'Premium sovrin berish',
                                  icon: const Icon(Icons.workspace_premium,
                                      color: Colors.amber),
                                  onPressed: () => _grantPremiumToUser(u),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
    );
  }
}

// ============================================================
// 5. ADMIN PANEL: PRO TURNIR YARATISH VA BOSHQARISH TABI
// ============================================================
class AdminProTournamentsTab extends StatefulWidget {
  final String baseUrl;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final void Function(String text, {bool isError}) showMsg;
  final VoidCallback onTournamentsChanged;

  const AdminProTournamentsTab({
    super.key,
    required this.baseUrl,
    required this.authHeaders,
    required this.showMsg,
    required this.onTournamentsChanged,
  });

  @override
  State<AdminProTournamentsTab> createState() => _AdminProTournamentsTabState();
}

class _AdminProTournamentsTabState extends State<AdminProTournamentsTab> {
  final _titleCtrl = TextEditingController();
  final _booksCtrl = TextEditingController();
  final _prizeCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _durationCtrl = TextEditingController(text: '15');

  DateTime _startTime = DateTime.now();
  DateTime _endTime = DateTime.now().add(const Duration(hours: 2));
  bool _isVip = false;
  bool _loading = true;
  List<dynamic> _tournaments = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _booksCtrl.dispose();
    _prizeCtrl.dispose();
    _descCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  String _fmt(DateTime dt) {
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:00';
  }

  Future<void> _pickDateTime({required bool isStart}) async {
    final initial = isStart ? _startTime : _endTime;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2025),
      lastDate: DateTime(2030),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (isStart) {
        _startTime = picked;
        if (!_endTime.isAfter(_startTime)) {
          _endTime = _startTime.add(const Duration(hours: 2));
        }
      } else {
        _endTime = picked;
      }
    });
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/tournaments'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _tournaments =
            List<dynamic>.from(_tpDecodeJson(res)['tournaments'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _create() async {
    if (_titleCtrl.text.trim().isEmpty || _booksCtrl.text.trim().isEmpty) {
      widget.showMsg('Turnir nomi va kitoblarini kiriting!', isError: true);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/admin/tournaments'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'title': _titleCtrl.text.trim(),
          'books_info': _booksCtrl.text.trim(),
          'prize': _prizeCtrl.text.trim(),
          'description': _descCtrl.text.trim(),
          'start_time': _fmt(_startTime),
          'end_time': _fmt(_endTime),
          'duration_min': int.tryParse(_durationCtrl.text.trim()) ?? 15,
          'is_vip': _isVip,
        }),
      );
      if (res.statusCode == 200) {
        _titleCtrl.clear();
        _booksCtrl.clear();
        _prizeCtrl.clear();
        _descCtrl.clear();
        _isVip = false;
        widget.showMsg(
            'Pro Turnir yaratildi! Endi "Savollar" bo‘limidan savollar qo‘shing.');
        await _load();
        widget.onTournamentsChanged();
      } else {
        widget.showMsg(_tpErrorDetail(res, 'Xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _delete(int id) async {
    try {
      final res = await http.delete(
        Uri.parse('${widget.baseUrl}/admin/tournaments/$id'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        widget.showMsg('Turnir o‘chirildi.');
        await _load();
        widget.onTournamentsChanged();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Yangi Pro Turnir yaratish',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(
              labelText: 'Turnir nomi (masalan: Dekabr Kitobxonlar Turniri)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _booksCtrl,
          decoration: const InputDecoration(
              labelText: 'Qaysi kitoblar bo‘yicha?',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _prizeCtrl,
                decoration: const InputDecoration(
                    labelText: 'Sovrin (masalan: 200 000 so‘m / 1 oy Premium)',
                    border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _durationCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Vaqt (daq)', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _descCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'Qisqa izoh / qoidalar (ixtiyoriy)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Colors.grey.shade600),
          ),
          leading: const Icon(Icons.play_circle_outline),
          title: const Text('Boshlanish vaqti'),
          subtitle: Text(_fmt(_startTime)),
          trailing: const Text('Tanlash',
              style: TextStyle(fontWeight: FontWeight.bold)),
          onTap: () => _pickDateTime(isStart: true),
        ),
        const SizedBox(height: 8),
        ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Colors.grey.shade600),
          ),
          leading: const Icon(Icons.stop_circle_outlined),
          title: const Text('Tugash vaqti'),
          subtitle: Text(_fmt(_endTime)),
          trailing: const Text('Tanlash',
              style: TextStyle(fontWeight: FontWeight.bold)),
          onTap: () => _pickDateTime(isStart: false),
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_isVip
              ? 'VIP Turnir (faqat Premium a’zolar uchun)'
              : 'Bepul Turnir (hamma qatnasha oladi)'),
          secondary: Icon(Icons.workspace_premium,
              color: _isVip ? Colors.amber : Colors.grey),
          value: _isVip,
          onChanged: (v) => setState(() => _isVip = v),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _create,
          icon: const Icon(Icons.add_circle),
          label: const Text('Turnir yaratish'),
        ),
        const Divider(height: 36),
        const Text('Mavjud turnirlar',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_tournaments.isEmpty)
          const Text('Hozircha turnirlar yo‘q.')
        else
          ..._tournaments.map((item) {
            final t = _tpAsMap(item);
            return Card(
              child: ListTile(
                leading: Icon(
                  t['is_vip'] == true
                      ? Icons.workspace_premium
                      : Icons.emoji_events,
                  color: t['is_vip'] == true ? Colors.amber : _tpOrange,
                ),
                title: Text((t['title'] ?? '').toString()),
                subtitle: Text(
                  '${_tpAsInt(t['questions_count'])} savol • ${_tpAsInt(t['participants_count'])} ishtirokchi • ${_tpAsInt(t['duration_min'])} daq\n${t['start_time']} → ${t['end_time']}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => _delete(_tpAsInt(t['id'])),
                ),
              ),
            );
          }),
      ],
    );
  }
}

// ============================================================
// 6. ADMIN PANEL: TURNIR SAVOLLARI BAZASI TABI
// ============================================================
class AdminTournamentQuestionsTab extends StatefulWidget {
  final String baseUrl;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final void Function(String text, {bool isError}) showMsg;
  final int refreshTrigger;

  const AdminTournamentQuestionsTab({
    super.key,
    required this.baseUrl,
    required this.authHeaders,
    required this.showMsg,
    required this.refreshTrigger,
  });

  @override
  State<AdminTournamentQuestionsTab> createState() =>
      _AdminTournamentQuestionsTabState();
}

class _AdminTournamentQuestionsTabState
    extends State<AdminTournamentQuestionsTab> {
  List<dynamic> _tournaments = [];
  int? _selectedTournamentId;
  List<dynamic> _questions = [];
  bool _loading = true;

  final _qCtrl = TextEditingController();
  final _aCtrl = TextEditingController();
  final _bCtrl = TextEditingController();
  final _cCtrl = TextEditingController();
  final _dCtrl = TextEditingController();
  String _correct = 'A';

  @override
  void initState() {
    super.initState();
    _loadTournaments();
  }

  @override
  void didUpdateWidget(covariant AdminTournamentQuestionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      _loadTournaments();
    }
  }

  @override
  void dispose() {
    _qCtrl.dispose();
    _aCtrl.dispose();
    _bCtrl.dispose();
    _cCtrl.dispose();
    _dCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTournaments() async {
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/tournaments'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _tournaments =
            List<dynamic>.from(_tpDecodeJson(res)['tournaments'] ?? []);
        if (_tournaments.isNotEmpty) {
          final exists = _tournaments
              .any((t) => _tpAsInt(_tpAsMap(t)['id']) == _selectedTournamentId);
          if (!exists) {
            _selectedTournamentId = _tpAsInt(_tpAsMap(_tournaments.first)['id']);
          }
          await _loadQuestions();
        } else {
          _selectedTournamentId = null;
          _questions = [];
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadQuestions() async {
    if (_selectedTournamentId == null) return;
    try {
      final res = await http.get(
        Uri.parse(
            '${widget.baseUrl}/admin/tournaments/$_selectedTournamentId/questions'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _questions =
            List<dynamic>.from(_tpDecodeJson(res)['questions'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _addQuestion() async {
    if (_selectedTournamentId == null) return;
    if (_qCtrl.text.trim().isEmpty ||
        _aCtrl.text.trim().isEmpty ||
        _bCtrl.text.trim().isEmpty ||
        _cCtrl.text.trim().isEmpty ||
        _dCtrl.text.trim().isEmpty) {
      widget.showMsg('Savol va barcha A/B/C/D variantlarni to‘ldiring!',
          isError: true);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse(
            '${widget.baseUrl}/admin/tournaments/$_selectedTournamentId/questions'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'question': _qCtrl.text.trim(),
          'option_a': _aCtrl.text.trim(),
          'option_b': _bCtrl.text.trim(),
          'option_c': _cCtrl.text.trim(),
          'option_d': _dCtrl.text.trim(),
          'correct_option': _correct,
        }),
      );
      if (res.statusCode == 200) {
        _qCtrl.clear();
        _aCtrl.clear();
        _bCtrl.clear();
        _cCtrl.clear();
        _dCtrl.clear();
        widget.showMsg('Savol turnir bazasiga qo‘shildi!');
        await _loadQuestions();
      } else {
        widget.showMsg(_tpErrorDetail(res, 'Xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _deleteQuestion(int qId) async {
    try {
      final res = await http.delete(
        Uri.parse('${widget.baseUrl}/admin/tournament-questions/$qId'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        widget.showMsg('Savol o‘chirildi.');
        await _loadQuestions();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_tournaments.isEmpty) {
      return const Center(
          child: Text('Avval "Turnir" bo‘limida yangi turnir yarating.'));
    }

    final validId = _tournaments
            .any((t) => _tpAsInt(_tpAsMap(t)['id']) == _selectedTournamentId)
        ? _selectedTournamentId
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Turnirga oldindan savol qo‘shish',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: validId,
          decoration: const InputDecoration(
              labelText: 'Turnirni tanlang', border: OutlineInputBorder()),
          items: _tournaments.map((item) {
            final t = _tpAsMap(item);
            return DropdownMenuItem<int>(
              value: _tpAsInt(t['id']),
              child: Text((t['title'] ?? 'Turnir').toString()),
            );
          }).toList(),
          onChanged: (v) {
            setState(() => _selectedTournamentId = v);
            _loadQuestions();
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _qCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'Savol matni', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _aCtrl,
          decoration: const InputDecoration(
              labelText: 'A variant', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _bCtrl,
          decoration: const InputDecoration(
              labelText: 'B variant', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cCtrl,
          decoration: const InputDecoration(
              labelText: 'C variant', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _dCtrl,
          decoration: const InputDecoration(
              labelText: 'D variant', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: _correct,
          decoration: const InputDecoration(
              labelText: 'To‘g‘ri javob', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'A', child: Text('A')),
            DropdownMenuItem(value: 'B', child: Text('B')),
            DropdownMenuItem(value: 'C', child: Text('C')),
            DropdownMenuItem(value: 'D', child: Text('D')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _correct = v);
          },
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _addQuestion,
          icon: const Icon(Icons.add),
          label: const Text('Savolni saqlash'),
        ),
        const Divider(height: 36),
        Text('Shu turnir savollari (${_questions.length} ta)',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_questions.isEmpty)
          const Text('Bu turnirda hali savollar yo‘q.')
        else
          ...List.generate(_questions.length, (i) {
            final q = _tpAsMap(_questions[i]);
            return Card(
              child: ListTile(
                title: Text('${i + 1}. ${q['question'] ?? ''}'),
                subtitle: Text('To‘g‘ri javob: ${q['correct_option'] ?? '-'}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => _deleteQuestion(_tpAsInt(q['id'])),
                ),
              ),
            );
          }),
      ],
    );
  }
}

// ============================================================
// 7. ADMIN PANEL: SOVRINLAR VA G'OLIBLAR ARIZALARI TABI
// ============================================================
class AdminPrizeClaimsTab extends StatefulWidget {
  final String baseUrl;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final void Function(String text, {bool isError}) showMsg;

  const AdminPrizeClaimsTab({
    super.key,
    required this.baseUrl,
    required this.authHeaders,
    required this.showMsg,
  });

  @override
  State<AdminPrizeClaimsTab> createState() => _AdminPrizeClaimsTabState();
}

class _AdminPrizeClaimsTabState extends State<AdminPrizeClaimsTab> {
  List<dynamic> _claims = [];
  String _filter = 'all';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final q = _filter == 'all' ? '' : '?status=$_filter';
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/admin/prize-claims$q'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _claims = List<dynamic>.from(_tpDecodeJson(res)['claims'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _copy(String label, String text) {
    Clipboard.setData(ClipboardData(text: text));
    widget.showMsg('$label nusxalandi: $text');
  }

  Future<void> _deliverDialog(Map<String, dynamic> c,
      {required bool withPremium}) async {
    final noteCtrl = TextEditingController();
    final daysCtrl = TextEditingController(text: withPremium ? '30' : '0');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(withPremium
            ? 'Premium berish + Topshirildi'
            : 'Sovrinni topshirildi deb belgilash'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
                '${c['full_name'] ?? c['username']} (${_tpRankMedal(_tpAsInt(c['rank']))} ${_tpAsInt(c['rank'])}-o‘rin)'),
            if (withPremium) ...[
              const SizedBox(height: 12),
              TextField(
                controller: daysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Premium kunlari (masalan: 30)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Admin izohi (ixtiyoriy)',
                hintText: 'Masalan: Telegram orqali topshirildi',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor qilish'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tasdiqlash'),
          ),
        ],
      ),
    );

    final note = noteCtrl.text.trim();
    final days = withPremium ? (int.tryParse(daysCtrl.text.trim()) ?? 30) : 0;
    noteCtrl.dispose();
    daysCtrl.dispose();
    if (confirmed != true) return;

    try {
      final res = await http.post(
        Uri.parse(
            '${widget.baseUrl}/admin/prize-claims/${_tpAsInt(c['id'])}/deliver'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'admin_note': note,
          'grant_premium_days': days,
        }),
      );
      if (res.statusCode == 200) {
        widget.showMsg(days > 0
            ? '$days kunlik Premium yoqildi va topshirildi deb belgilandi!'
            : 'Sovrin topshirildi deb belgilandi!');
        await _load();
      } else {
        widget.showMsg(_tpErrorDetail(res, 'Xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Barchasi'),
                selected: _filter == 'all',
                onSelected: (_) {
                  setState(() => _filter = 'all');
                  _load();
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Kutilmoqda'),
                selected: _filter == 'pending',
                onSelected: (_) {
                  setState(() => _filter = 'pending');
                  _load();
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Topshirildi'),
                selected: _filter == 'delivered',
                onSelected: (_) {
                  setState(() => _filter = 'delivered');
                  _load();
                },
              ),
              const Spacer(),
              IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _claims.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Hozircha sovrin arizalari yo‘q.\nTurnirda Top-3 ga kirgan g‘oliblar "Sovrinni olish" ni bosganda shu yerda ko‘rinadi.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _claims.length,
                      itemBuilder: (_, i) {
                        final c = _tpAsMap(_claims[i]);
                        final rank = _tpAsInt(c['rank']);
                        final delivered = c['status'] == 'delivered';
                        final phone = (c['phone'] ?? '').toString();
                        final tg = (c['telegram_username'] ?? '').toString();
                        final note = (c['note'] ?? '').toString();
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: (delivered ? Colors.green : Colors.amber)
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '${_tpRankMedal(rank)} ${c['full_name'] ?? c['username']}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16),
                                    ),
                                    const Spacer(),
                                    Chip(
                                      label: Text(
                                        delivered
                                            ? 'Topshirildi ✅'
                                            : 'Kutilmoqda',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: delivered
                                              ? Colors.green
                                              : Colors.amber,
                                        ),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                                Text(
                                  'Turnir: ${c['tournament_title'] ?? '-'}  •  Natija: ${_tpAsInt(c['score'])}/${_tpAsInt(c['total'])}',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.grey.shade400),
                                ),
                                if ((c['tournament_prize'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  Text(
                                    'Sovrin: ${c['tournament_prize']}',
                                    style: const TextStyle(
                                        color: Colors.amber,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13),
                                  ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    if (phone.isNotEmpty)
                                      ActionChip(
                                        avatar:
                                            const Icon(Icons.phone, size: 16),
                                        label: Text(phone),
                                        onPressed: () =>
                                            _copy('Telefon', phone),
                                      ),
                                    if (tg.isNotEmpty)
                                      ActionChip(
                                        avatar:
                                            const Icon(Icons.send, size: 16),
                                        label: Text(tg),
                                        onPressed: () => _copy('Telegram', tg),
                                      ),
                                  ],
                                ),
                                if (note.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text('G‘olib izohi: $note',
                                      style: const TextStyle(fontSize: 12.5)),
                                ],
                                if (delivered &&
                                    (c['admin_note'] ?? '')
                                        .toString()
                                        .isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text('Admin izohi: ${c['admin_note']}',
                                      style: const TextStyle(
                                          color: Colors.green, fontSize: 12.5)),
                                ],
                                if (!delivered) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                              backgroundColor: Colors.green),
                                          onPressed: () => _deliverDialog(c,
                                              withPremium: false),
                                          icon:
                                              const Icon(Icons.check, size: 18),
                                          label: const Text('Topshirildi'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: Colors.amber,
                                            foregroundColor: Colors.black,
                                          ),
                                          onPressed: () => _deliverDialog(c,
                                              withPremium: true),
                                          icon: const Icon(
                                              Icons.workspace_premium,
                                              size: 18),
                                          label: const Text('Premium berish'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
