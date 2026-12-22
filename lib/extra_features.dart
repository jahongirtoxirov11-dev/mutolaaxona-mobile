import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

// Yordamchi funksiyalar (mustaqil ishlashi uchun)
Map<String, dynamic> _exAsMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return {};
}

Map<String, dynamic> _exDecodeJson(http.Response res) {
  try {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return {};
}

String _exErrorDetail(http.Response res, String fallback) {
  final data = _exDecodeJson(res);
  final detail = data['detail'];
  if (detail != null && detail.toString().trim().isNotEmpty) {
    return detail.toString();
  }
  return fallback;
}

int _exAsInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _exAsDouble(dynamic value, [double fallback = 0.0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

String _exResolveUrl(String baseUrl, String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '';
  if (t.startsWith('http://') || t.startsWith('https://')) return t;
  return '$baseUrl${t.startsWith('/') ? t : '/$t'}';
}

// ============================================================
// 1. PREMIUM OBUNA VA CHEK YUBORISH SAHIFASI
// ============================================================
class PremiumPage extends StatefulWidget {
  final String baseUrl;
  final bool Function() isLoggedIn;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<bool> Function(BuildContext context) onRequireAuth;
  final Future<void> Function() onRefreshMe;
  final VoidCallback onSessionExpired;

  const PremiumPage({
    super.key,
    required this.baseUrl,
    required this.isLoggedIn,
    required this.authHeaders,
    required this.onRequireAuth,
    required this.onRefreshMe,
    required this.onSessionExpired,
  });

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> {
  bool _loading = true;
  bool _uploading = false;
  bool _submitting = false;
  Map<String, dynamic> _info = {};
  List<dynamic> _myReceipts = [];
  String _uploadedReceiptUrl = '';
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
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
      final infoRes = await http.get(
        Uri.parse('${widget.baseUrl}/premium/info'),
        headers: widget.authHeaders(),
      );
      if (infoRes.statusCode == 200) {
        _info = _exDecodeJson(infoRes);
      }
      if (widget.isLoggedIn()) {
        final recRes = await http.get(
          Uri.parse('${widget.baseUrl}/premium/my-receipts'),
          headers: widget.authHeaders(),
        );
        if (recRes.statusCode == 200) {
          _myReceipts = List<dynamic>.from(_exDecodeJson(recRes)['receipts'] ?? []);
        } else if (recRes.statusCode == 401) {
          widget.onSessionExpired();
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickAndUploadReceipt() async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        _showMsg('Rasmni o‘qib bo‘lmadi.', isError: true);
        return;
      }

      setState(() => _uploading = true);
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('${widget.baseUrl}/premium/upload-receipt'),
      );
      req.headers.addAll(widget.authHeaders());
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: file.name.isNotEmpty ? file.name : 'receipt.jpg',
        ),
      );
      final streamed = await req.send();
      final res = await http.Response.fromStream(streamed);
      final data = _exDecodeJson(res);
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() {
          _uploadedReceiptUrl = (data['receipt_url'] ?? '').toString();
        });
        _showMsg('Chek rasmi yuklandi! Endi "Chekni yuborish" tugmasini bosing.');
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        _showMsg(_exErrorDetail(res, 'Yuklashda xatolik'), isError: true);
      }
    } catch (e) {
      _showMsg('Xatolik: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submitReceipt() async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
    }
    if (_uploadedReceiptUrl.isEmpty) {
      _showMsg('Avval chek rasmini yuklang!', isError: true);
      return;
    }

    setState(() => _submitting = true);
    try {
      final days = _exAsInt(_info['premium_days'], 30);
      final price = _exAsInt(_info['premium_price'], 25000);
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/premium/submit-receipt'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'plan_name': '$days kunlik Premium',
          'amount': price,
          'receipt_url': _uploadedReceiptUrl,
          'note': _noteCtrl.text.trim(),
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        _uploadedReceiptUrl = '';
        _noteCtrl.clear();
        _showMsg('Chek yuborildi! Admin tasdiqlagach Premium yoqiladi.');
        await widget.onRefreshMe();
        await _loadData();
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        _showMsg(_exErrorDetail(res, 'Yuborishda xatolik'), isError: true);
      }
    } catch (_) {
      _showMsg('Server bilan aloqa xatosi.', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _statusText(String s) {
    switch (s) {
      case 'approved':
        return 'Tasdiqlangan';
      case 'rejected':
        return 'Rad etilgan';
      default:
        return 'Tekshirilmoqda';
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.amber;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPremium = _info['is_premium'] == true;
    final until = (_info['premium_until'] ?? '').toString();
    final card = (_info['payment_card'] ?? '').toString();
    final holder = (_info['payment_holder'] ?? '').toString();
    final price = _exAsInt(_info['premium_price'], 25000);
    final days = _exAsInt(_info['premium_days'], 30);
    final note = (_info['premium_note'] ?? '').toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Premium obuna'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadData),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isPremium
                          ? [const Color(0xFF2E7D32), const Color(0xFF66BB6A)]
                          : [const Color(0xFFF57C00), const Color(0xFFFFB300)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isPremium ? Icons.verified : Icons.workspace_premium,
                        color: Colors.white,
                        size: 48,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isPremium
                                  ? 'Premium faol!'
                                  : 'Premium obunaga o‘ting',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isPremium
                                  ? (until.isNotEmpty
                                      ? 'Amal qilish muddati: $until gacha'
                                      : 'Barcha pullik qismlar siz uchun ochiq!')
                                  : '$days kunlik obuna — $price so‘m. Barcha pullik qismlar va audiolar ochiladi.',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'To‘lov ma’lumotlari',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                card,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Karta raqamini nusxalash',
                              icon: const Icon(Icons.copy),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: card));
                                _showMsg('Karta raqami nusxalandi!');
                              },
                            ),
                          ],
                        ),
                        Text('Karta egasi: $holder'),
                        const SizedBox(height: 4),
                        Text(
                          'To‘lov summasi: $price so‘m ($days kun)',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Colors.blueAccent),
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            note,
                            style: TextStyle(
                                fontSize: 12.5, color: Colors.grey.shade500),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'To‘lov chekini yuborish',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 12),
                        if (_uploadedReceiptUrl.isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              _exResolveUrl(widget.baseUrl, _uploadedReceiptUrl),
                              height: 180,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        OutlinedButton.icon(
                          onPressed: _uploading ? null : _pickAndUploadReceipt,
                          icon: _uploading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.upload_file),
                          label: Text(_uploading
                              ? 'Yuklanmoqda...'
                              : (_uploadedReceiptUrl.isEmpty
                                  ? 'Chek rasmini tanlash'
                                  : 'Boshqa chek tanlash')),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _noteCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Izoh (ixtiyoriy, masalan: Payme orqali)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _submitting ? null : _submitReceipt,
                          icon: const Icon(Icons.send),
                          label: Text(_submitting
                              ? 'Yuborilmoqda...'
                              : 'Chekni yuborish'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_myReceipts.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'Mening cheklarim',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ..._myReceipts.map((item) {
                    final r = _exAsMap(item);
                    final st = (r['status'] ?? 'pending').toString();
                    final adminNote = (r['admin_note'] ?? '').toString();
                    return Card(
                      child: ListTile(
                        leading: Icon(Icons.receipt_long,
                            color: _statusColor(st)),
                        title: Text(
                            '${r['plan_name'] ?? 'Premium'} • ${_exAsInt(r['amount'])} so‘m'),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Holat: ${_statusText(st)}',
                              style: TextStyle(
                                color: _statusColor(st),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text('${r['created_at'] ?? ''}',
                                style: const TextStyle(fontSize: 12)),
                            if (adminNote.isNotEmpty)
                              Text('Admin izohi: $adminNote',
                                  style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
    );
  }
}

// ============================================================
// 2. KITOB TESTI (QUIZ) SAHIFASI
// ============================================================
class BookQuizPage extends StatefulWidget {
  final String baseUrl;
  final int bookId;
  final String bookTitle;
  final bool Function() isLoggedIn;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<bool> Function(BuildContext context) onRequireAuth;
  final Future<void> Function() onRefreshMe;
  final VoidCallback onSessionExpired;

  const BookQuizPage({
    super.key,
    required this.baseUrl,
    required this.bookId,
    required this.bookTitle,
    required this.isLoggedIn,
    required this.authHeaders,
    required this.onRequireAuth,
    required this.onRefreshMe,
    required this.onSessionExpired,
  });

  @override
  State<BookQuizPage> createState() => _BookQuizPageState();
}

class _BookQuizPageState extends State<BookQuizPage> {
  bool _loading = true;
  bool _submitting = false;
  List<dynamic> _questions = [];
  int? _bestScore;
  final Map<int, String> _selected = {};
  Map<String, dynamic>? _resultData;

  @override
  void initState() {
    super.initState();
    _loadQuiz();
  }

  Future<void> _loadQuiz() async {
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/books/${widget.bookId}/quiz'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _exDecodeJson(res);
        _questions = List<dynamic>.from(data['questions'] ?? []);
        _bestScore = data['best_score'] == null
            ? null
            : _exAsInt(data['best_score']);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _submit() async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
    }
    if (_selected.length < _questions.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.orange,
          content: Text('Iltimos, barcha savollarga javob belgilang!'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final payload = <String, String>{};
      _selected.forEach((k, v) => payload['$k'] = v);
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/books/${widget.bookId}/quiz/submit'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({'answers': payload}),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = _exDecodeJson(res);
        setState(() {
          _resultData = data;
          _bestScore = _exAsInt(data['best_score']);
        });
        await widget.onRefreshMe();
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_exErrorDetail(res, 'Testni yuborishda xatolik')),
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
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final resultMap = <int, Map<String, dynamic>>{};
    if (_resultData != null && _resultData!['results'] is List) {
      for (final item in _resultData!['results'] as List) {
        final m = _exAsMap(item);
        resultMap[_exAsInt(m['question_id'])] = m;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.bookTitle} — Test'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _questions.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Bu kitob uchun hozircha test savollari yo‘q.'),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (_bestScore != null)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.emoji_events,
                              color: Colors.amber),
                          title: Text(
                              'Eng yaxshi natijangiz: $_bestScore / ${_questions.length}'),
                          subtitle: const Text(
                              'Har bir yangi to‘g‘ri javob uchun +5 ball beriladi'),
                        ),
                      ),
                    if (_resultData != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.green),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'Natija: ${_resultData!['score']} / ${_resultData!['total']} (${_resultData!['percent']}%)',
                              style: const TextStyle(
                                  fontSize: 19, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _exAsInt(_resultData!['points_added']) > 0
                                  ? '+${_resultData!['points_added']} ball qo‘shildi!'
                                  : 'Ajoyib! Natijani yaxshilasangiz yana ball olasiz.',
                              style: const TextStyle(
                                  color: Colors.green,
                                  fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () {
                                setState(() {
                                  _resultData = null;
                                  _selected.clear();
                                });
                              },
                              icon: const Icon(Icons.replay),
                              label: const Text('Qaytadan yechish'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    ...List.generate(_questions.length, (idx) {
                      final q = _exAsMap(_questions[idx]);
                      final qId = _exAsInt(q['id']);
                      final chosen = _selected[qId];
                      final resItem = resultMap[qId];

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${idx + 1}. ${q['question'] ?? ''}',
                                style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 10),
                              for (final entry in {
                                'A': q['option_a'],
                                'B': q['option_b'],
                                'C': q['option_c'],
                                'D': q['option_d'],
                              }.entries)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: resItem != null
                                            ? (entry.key ==
                                                    resItem['correct_option']
                                                ? Colors.green
                                                    .withValues(alpha: 0.2)
                                                : (entry.key == chosen &&
                                                        resItem['is_correct'] !=
                                                            true
                                                    ? Colors.red
                                                        .withValues(alpha: 0.2)
                                                    : null))
                                            : (chosen == entry.key
                                                ? Colors.blueAccent
                                                    .withValues(alpha: 0.2)
                                                : null),
                                        side: BorderSide(
                                          color: resItem != null
                                              ? (entry.key ==
                                                      resItem['correct_option']
                                                  ? Colors.green
                                                  : (entry.key == chosen &&
                                                          resItem[
                                                                  'is_correct'] !=
                                                              true
                                                      ? Colors.red
                                                      : Colors.grey.withValues(
                                                          alpha: 0.4)))
                                              : (chosen == entry.key
                                                  ? Colors.blueAccent
                                                  : Colors.grey
                                                      .withValues(alpha: 0.4)),
                                          width: chosen == entry.key ? 2 : 1,
                                        ),
                                      ),
                                      onPressed: _resultData != null
                                          ? null
                                          : () => setState(
                                              () => _selected[qId] = entry.key),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                            '${entry.key}) ${entry.value}'),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (_resultData == null) ...[
                      const SizedBox(height: 6),
                      FilledButton.icon(
                        onPressed: _submitting ? null : _submit,
                        icon: const Icon(Icons.check_circle),
                        label: Text(_submitting
                            ? 'Tekshirilmoqda...'
                            : 'Testni yakunlash'),
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14)),
                      ),
                    ],
                  ],
                ),
    );
  }
}

// ============================================================
// 3. BAHO VA IZOHLAR SAHIFASI
// ============================================================
class BookReviewsPage extends StatefulWidget {
  final String baseUrl;
  final int bookId;
  final String bookTitle;
  final bool Function() isLoggedIn;
  final bool Function() isAdmin;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<bool> Function(BuildContext context) onRequireAuth;
  final VoidCallback onSessionExpired;

  const BookReviewsPage({
    super.key,
    required this.baseUrl,
    required this.bookId,
    required this.bookTitle,
    required this.isLoggedIn,
    required this.isAdmin,
    required this.authHeaders,
    required this.onRequireAuth,
    required this.onSessionExpired,
  });

  @override
  State<BookReviewsPage> createState() => _BookReviewsPageState();
}

class _BookReviewsPageState extends State<BookReviewsPage> {
  bool _loading = true;
  bool _saving = false;
  double _avgRating = 0;
  List<dynamic> _reviews = [];
  int _myRating = 5;
  bool _hasMyReview = false;
  final _commentCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadReviews();
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadReviews() async {
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/books/${widget.bookId}/reviews'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        final data = _exDecodeJson(res);
        _avgRating = _exAsDouble(data['avg_rating']);
        _reviews = List<dynamic>.from(data['reviews'] ?? []);
        final myRev = data['my_review'];
        if (myRev is Map) {
          _hasMyReview = true;
          _myRating = _exAsInt(myRev['rating'], 5);
          _commentCtrl.text = (myRev['comment'] ?? '').toString();
        } else {
          _hasMyReview = false;
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveReview() async {
    if (!widget.isLoggedIn()) {
      final ok = await widget.onRequireAuth(context);
      if (!ok) return;
    }
    setState(() => _saving = true);
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/books/${widget.bookId}/reviews'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'rating': _myRating,
          'comment': _commentCtrl.text.trim(),
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Baho va izohingiz saqlandi!'),
          ),
        );
        await _loadReviews();
      } else {
        if (res.statusCode == 401) widget.onSessionExpired();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text(_exErrorDetail(res, 'Saqlashda xatolik')),
          ),
        );
      }
    } catch (_) {}
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _deleteMyReview() async {
    try {
      final res = await http.delete(
        Uri.parse('${widget.baseUrl}/books/${widget.bookId}/reviews'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _commentCtrl.clear();
        _myRating = 5;
        await _loadReviews();
      }
    } catch (_) {}
  }

  Future<void> _adminDeleteReview(int reviewId) async {
    try {
      final res = await http.delete(
        Uri.parse('${widget.baseUrl}/admin/reviews/$reviewId'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        await _loadReviews();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.bookTitle} — Izohlar'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Icon(Icons.star_rounded,
                            color: Colors.amber, size: 46),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _avgRating > 0
                                  ? '${_avgRating.toStringAsFixed(1)} / 5.0'
                                  : 'Hali baholanmagan',
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold),
                            ),
                            Text('${_reviews.length} ta izoh',
                                style: TextStyle(color: Colors.grey.shade500)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _hasMyReview
                                  ? 'Mening bahoyimni tahrirlash'
                                  : 'Baho va izoh qoldirish',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            if (_hasMyReview)
                              TextButton(
                                onPressed: _deleteMyReview,
                                style: TextButton.styleFrom(
                                    foregroundColor: Colors.red),
                                child: const Text('O‘chirish'),
                              ),
                          ],
                        ),
                        Row(
                          children: List.generate(5, (i) {
                            final star = i + 1;
                            return IconButton(
                              onPressed: () => setState(() => _myRating = star),
                              icon: Icon(
                                star <= _myRating
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                color: Colors.amber,
                                size: 32,
                              ),
                            );
                          }),
                        ),
                        TextField(
                          controller: _commentCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            hintText: 'Kitob haqida fikringizni yozing...',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _saveReview,
                            icon: const Icon(Icons.send),
                            label: Text(_saving ? 'Saqlanmoqda...' : 'Saqlash'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Barcha izohlar',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_reviews.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                        child: Text('Hozircha izoh yo‘q. Birinchi bo‘ling!')),
                  )
                else
                  ..._reviews.map((item) {
                    final r = _exAsMap(item);
                    final rating = _exAsInt(r['rating']);
                    final comment = (r['comment'] ?? '').toString();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                r['full_name'] ?? r['username'] ?? 'Foydalanuvchi',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(
                                5,
                                (i) => Icon(
                                  i < rating
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  color: Colors.amber,
                                  size: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (comment.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(comment),
                            ],
                            const SizedBox(height: 4),
                            Text(
                              '${r['updated_at'] ?? ''}',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                        trailing: widget.isAdmin()
                            ? IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.red),
                                onPressed: () =>
                                    _adminDeleteReview(_exAsInt(r['id'])),
                              )
                            : null,
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}

// ============================================================
// 4. ADMIN PANEL: CHEKLAR VA TO'LOV SOZLAMALARI TABI
// ============================================================
class AdminReceiptsTab extends StatefulWidget {
  final String baseUrl;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final void Function(String text, {bool isError}) showMsg;

  const AdminReceiptsTab({
    super.key,
    required this.baseUrl,
    required this.authHeaders,
    required this.showMsg,
  });

  @override
  State<AdminReceiptsTab> createState() => _AdminReceiptsTabState();
}

class _AdminReceiptsTabState extends State<AdminReceiptsTab> {
  bool _loading = true;
  List<dynamic> _receipts = [];
  final _cardCtrl = TextEditingController();
  final _holderCtrl = TextEditingController();
  final _priceCtrl = TextEditingController(text: '25000');
  final _daysCtrl = TextEditingController(text: '30');
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _cardCtrl.dispose();
    _holderCtrl.dispose();
    _priceCtrl.dispose();
    _daysCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (mounted) setState(() => _loading = true);
    try {
      final infoRes = await http.get(
        Uri.parse('${widget.baseUrl}/premium/info'),
        headers: widget.authHeaders(),
      );
      if (infoRes.statusCode == 200) {
        final info = _exDecodeJson(infoRes);
        _cardCtrl.text = (info['payment_card'] ?? '').toString();
        _holderCtrl.text = (info['payment_holder'] ?? '').toString();
        _priceCtrl.text = '${_exAsInt(info['premium_price'], 25000)}';
        _daysCtrl.text = '${_exAsInt(info['premium_days'], 30)}';
        _noteCtrl.text = (info['premium_note'] ?? '').toString();
      }
      final recRes = await http.get(
        Uri.parse('${widget.baseUrl}/admin/receipts'),
        headers: widget.authHeaders(),
      );
      if (recRes.statusCode == 200) {
        _receipts = List<dynamic>.from(_exDecodeJson(recRes)['receipts'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveSettings() async {
    try {
      final res = await http.put(
        Uri.parse('${widget.baseUrl}/admin/premium/settings'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'payment_card': _cardCtrl.text.trim(),
          'payment_holder': _holderCtrl.text.trim(),
          'premium_price': int.tryParse(_priceCtrl.text.trim()) ?? 25000,
          'premium_days': int.tryParse(_daysCtrl.text.trim()) ?? 30,
          'premium_note': _noteCtrl.text.trim(),
        }),
      );
      if (res.statusCode == 200) {
        widget.showMsg('To‘lov sozlamalari saqlandi!');
      } else {
        widget.showMsg(_exErrorDetail(res, 'Saqlashda xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _reviewReceipt(int id, String action) async {
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 30;
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/admin/receipts/$id/review'),
        headers: widget.authHeaders(jsonContent: true),
        body: jsonEncode({
          'action': action,
          'days': days,
          'admin_note': action == 'approve'
              ? '$days kunlik Premium yoqildi'
              : 'Chek tasdiqlanmadi',
        }),
      );
      if (res.statusCode == 200) {
        widget.showMsg(action == 'approve'
            ? 'Chek tasdiqlandi va Premium yoqildi!'
            : 'Chek rad etildi.');
        await _loadAll();
      } else {
        widget.showMsg(_exErrorDetail(res, 'Xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  void _showReceiptImage(String url) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.network(_exResolveUrl(widget.baseUrl, url)),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Yopish'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Karta va narx sozlamalari',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        TextField(
          controller: _cardCtrl,
          decoration: const InputDecoration(
              labelText: 'Karta raqami', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _holderCtrl,
          decoration: const InputDecoration(
              labelText: 'Karta egasi', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Narx (so‘m)', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _daysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Muddat (kun)', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _noteCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'Foydalanuvchiga eslatma',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _saveSettings,
          icon: const Icon(Icons.save),
          label: const Text('Sozlamalarni saqlash'),
        ),
        const Divider(height: 34),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Yuborilgan cheklar',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loadAll),
          ],
        ),
        const SizedBox(height: 8),
        if (_receipts.isEmpty)
          const Text('Hozircha cheklar yo‘q.')
        else
          ..._receipts.map((item) {
            final r = _exAsMap(item);
            final id = _exAsInt(r['id']);
            final st = (r['status'] ?? 'pending').toString();
            final recUrl = (r['receipt_url'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${r['full_name'] ?? ''} (@${r['username'] ?? ''})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Chip(
                          label: Text(
                            st == 'approved'
                                ? 'Tasdiqlangan'
                                : st == 'rejected'
                                    ? 'Rad etilgan'
                                    : 'Kutilmoqda',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    Text(
                        '${r['plan_name'] ?? ''} • ${_exAsInt(r['amount'])} so‘m'),
                    if ((r['note'] ?? '').toString().isNotEmpty)
                      Text('Izoh: ${r['note']}'),
                    Text('${r['created_at'] ?? ''}',
                        style:
                            TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _showReceiptImage(recUrl),
                          icon: const Icon(Icons.image, size: 18),
                          label: const Text('Chekni ko‘rish'),
                        ),
                        if (st == 'pending') ...[
                          FilledButton.icon(
                            onPressed: () => _reviewReceipt(id, 'approve'),
                            style: FilledButton.styleFrom(
                                backgroundColor: Colors.green),
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Tasdiqlash'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _reviewReceipt(id, 'reject'),
                            style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red),
                            icon: const Icon(Icons.close, size: 18),
                            label: const Text('Rad etish'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

// ============================================================
// 5. ADMIN PANEL: KITOB TESTI SAVOLLARI TABI
// ============================================================
class AdminQuizTab extends StatefulWidget {
  final String baseUrl;
  final List<dynamic> books;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final void Function(String text, {bool isError}) showMsg;

  const AdminQuizTab({
    super.key,
    required this.baseUrl,
    required this.books,
    required this.authHeaders,
    required this.showMsg,
  });

  @override
  State<AdminQuizTab> createState() => _AdminQuizTabState();
}

class _AdminQuizTabState extends State<AdminQuizTab> {
  int? _selectedBookId;
  List<dynamic> _questions = [];
  bool _loading = false;

  final _qCtrl = TextEditingController();
  final _aCtrl = TextEditingController();
  final _bCtrl = TextEditingController();
  final _cCtrl = TextEditingController();
  final _dCtrl = TextEditingController();
  String _correct = 'A';

  @override
  void initState() {
    super.initState();
    if (widget.books.isNotEmpty) {
      _selectedBookId = _exAsInt(_exAsMap(widget.books.first)['id']);
      _loadQuestions();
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

  Future<void> _loadQuestions() async {
    if (_selectedBookId == null) return;
    if (mounted) setState(() => _loading = true);
    try {
      final res = await http.get(
        Uri.parse('${widget.baseUrl}/books/$_selectedBookId/quiz'),
        headers: widget.authHeaders(),
      );
      if (res.statusCode == 200) {
        _questions = List<dynamic>.from(_exDecodeJson(res)['questions'] ?? []);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _addQuestion() async {
    if (_selectedBookId == null) return;
    if (_qCtrl.text.trim().isEmpty ||
        _aCtrl.text.trim().isEmpty ||
        _bCtrl.text.trim().isEmpty ||
        _cCtrl.text.trim().isEmpty ||
        _dCtrl.text.trim().isEmpty) {
      widget.showMsg('Savol va barcha variantlarni to‘ldiring!', isError: true);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse('${widget.baseUrl}/admin/books/$_selectedBookId/quiz'),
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
        widget.showMsg('Test savoli qo‘shildi!');
        await _loadQuestions();
      } else {
        widget.showMsg(_exErrorDetail(res, 'Xatolik'), isError: true);
      }
    } catch (_) {
      widget.showMsg('Server bilan aloqa xatosi', isError: true);
    }
  }

  Future<void> _deleteQuestion(int id) async {
    try {
      final res = await http.delete(
        Uri.parse('${widget.baseUrl}/admin/quiz/$id'),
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
    if (widget.books.isEmpty) {
      return const Center(child: Text('Avval "Kitob" bo‘limida kitob qo‘shing.'));
    }

    final validBookId = widget.books
            .any((b) => _exAsInt(_exAsMap(b)['id']) == _selectedBookId)
        ? _selectedBookId
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Kitobga test savoli qo‘shish',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: validBookId,
          decoration: const InputDecoration(
              labelText: 'Kitobni tanlang', border: OutlineInputBorder()),
          items: widget.books.map((item) {
            final b = _exAsMap(item);
            return DropdownMenuItem<int>(
              value: _exAsInt(b['id']),
              child: Text(b['title'] ?? 'Kitob'),
            );
          }).toList(),
          onChanged: (v) {
            setState(() => _selectedBookId = v);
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
          label: const Text('Test savolini saqlash'),
        ),
        const Divider(height: 34),
        const Text('Shu kitobning test savollari',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_questions.isEmpty)
          const Text('Bu kitobda hali test savollari yo‘q.')
        else
          ..._questions.map((item) {
            final q = _exAsMap(item);
            return Card(
              child: ListTile(
                title: Text(q['question'] ?? ''),
                subtitle: Text('To‘g‘ri javob: ${q['correct_option'] ?? '-'}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => _deleteQuestion(_exAsInt(q['id'])),
                ),
              ),
            );
          }),
      ],
    );
  }
}
