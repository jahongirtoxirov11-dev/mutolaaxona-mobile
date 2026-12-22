import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const Color _hpOrange = Color(0xFFFF8C42);
const Color _hpDeepOrange = Color(0xFFE65C1C);

Map<String, dynamic> _hpAsMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return {};
}

Map<String, dynamic> _hpDecode(http.Response res) {
  try {
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return {};
}

int _hpAsInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _hpAsDouble(dynamic value, [double fallback = 0.0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

String _hpResolveUrl(String baseUrl, String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '';
  if (t.startsWith('http://') || t.startsWith('https://')) return t;
  return '$baseUrl${t.startsWith('/') ? t : '/$t'}';
}

String _hpFormatTimer(int totalSec) {
  final safe = totalSec < 0 ? 0 : totalSec;
  final d = safe ~/ 86400;
  final h = (safe % 86400) ~/ 3600;
  final m = (safe % 3600) ~/ 60;
  final s = safe % 60;
  final hh = h.toString().padLeft(2, '0');
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  if (d > 0) return '${d}k $hh:$mm:$ss';
  if (h > 0) return '$hh:$mm:$ss';
  return '$mm:$ss';
}

class MutolaaHomePage extends StatefulWidget {
  final String baseUrl;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenTournament;
  final Listenable authListenable;
  final bool Function() isLoggedIn;
  final bool Function() isPremium;
  final String Function() fullName;
  final int Function() streakDays;
  final int? Function() currentUserId;
  final Map<String, String> Function({bool jsonContent}) authHeaders;
  final Future<void> Function(BuildContext context, Map<String, dynamic> book)
      onOpenBook;

  const MutolaaHomePage({
    super.key,
    required this.baseUrl,
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.onOpenTournament,
    required this.authListenable,
    required this.isLoggedIn,
    required this.isPremium,
    required this.fullName,
    required this.streakDays,
    required this.currentUserId,
    required this.authHeaders,
    required this.onOpenBook,
  });

  @override
  State<MutolaaHomePage> createState() => _MutolaaHomePageState();
}

class _MutolaaHomePageState extends State<MutolaaHomePage> {
  static const List<String> _categories = [
    'Barchasi',
    'Badiiy',
    'Bolalar',
    'Shaxsiy rivojlanish',
    'Tarix',
    'Biznes',
    'Ilmiy',
  ];

  List<dynamic> _books = [];
  List<dynamic> _filteredBooks = [];
  Map<String, dynamic>? _continueBook;
  Map<String, dynamic>? _featuredTournament;
  int _tournamentSecLeft = 0;

  String _selectedCategory = 'Barchasi';
  bool _isLoading = true;
  String _error = '';
  int? _lastUserId;

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _lastUserId = widget.currentUserId();
    widget.authListenable.addListener(_onAuthChanged);
    _loadAll();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _featuredTournament == null) return;
      if (_tournamentSecLeft > 0) {
        setState(() => _tournamentSecLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    widget.authListenable.removeListener(_onAuthChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    final uid = widget.currentUserId();
    if (_lastUserId != uid) {
      _lastUserId = uid;
      _loadAll();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadAll() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = '';
      });
    }

    try {
      final booksFuture = http.get(
        Uri.parse('${widget.baseUrl}/books'),
        headers: widget.authHeaders(),
      );
      final tournFuture = http.get(
        Uri.parse('${widget.baseUrl}/tournaments'),
        headers: widget.authHeaders(),
      );
      final readingFuture = widget.isLoggedIn()
          ? http.get(
              Uri.parse('${widget.baseUrl}/library?status=reading'),
              headers: widget.authHeaders(),
            )
          : Future<http.Response?>.value(null);

      final results = await Future.wait<dynamic>([
        booksFuture,
        tournFuture,
        readingFuture,
      ]);

      final booksRes = results[0] as http.Response;
      final tournRes = results[1] as http.Response;
      final readingRes = results[2] as http.Response?;

      if (booksRes.statusCode == 200) {
        _books = List<dynamic>.from(_hpDecode(booksRes)['books'] ?? []);
      } else {
        _error = 'Xatolik: ${booksRes.statusCode}';
      }

      if (tournRes.statusCode == 200) {
        final list =
            List<dynamic>.from(_hpDecode(tournRes)['tournaments'] ?? []);
        Map<String, dynamic>? picked;
        for (final item in list) {
          final m = _hpAsMap(item);
          if (m['phase'] == 'live') {
            picked = m;
            break;
          }
        }
        if (picked == null) {
          for (final item in list) {
            final m = _hpAsMap(item);
            if (m['phase'] == 'upcoming') {
              picked = m;
              break;
            }
          }
        }

        _featuredTournament = picked;
        if (picked != null) {
          _tournamentSecLeft = picked['phase'] == 'live'
              ? _hpAsInt(picked['seconds_to_end'])
              : _hpAsInt(picked['seconds_to_start']);
        } else {
          _tournamentSecLeft = 0;
        }
      }

      if (readingRes != null && readingRes.statusCode == 200) {
        final rBooks =
            List<dynamic>.from(_hpDecode(readingRes)['books'] ?? []);
        _continueBook = rBooks.isNotEmpty ? _hpAsMap(rBooks.first) : null;
      } else {
        _continueBook = null;
      }

      _applyFilters();
      if (mounted) setState(() => _isLoading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Backend serverga ulanib bo‘lmadi.\nmain.py ishlayotganini tekshiring.';
          _isLoading = false;
        });
      }
    }
  }

  void _applyFilters() {
    final q = _searchCtrl.text.trim().toLowerCase();
    _filteredBooks = _books.where((item) {
      final b = _hpAsMap(item);
      if (_selectedCategory != 'Barchasi' &&
          (b['category'] ?? '').toString() != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      final title = (b['title'] ?? '').toString().toLowerCase();
      final author = (b['author'] ?? '').toString().toLowerCase();
      final cat = (b['category'] ?? '').toString().toLowerCase();
      return title.contains(q) || author.contains(q) || cat.contains(q);
    }).toList();
  }

  List<dynamic> get _popularBooks {
    final list = _books.map(_hpAsMap).toList();
    list.sort((a, b) {
      final rCmp =
          _hpAsDouble(b['avg_rating']).compareTo(_hpAsDouble(a['avg_rating']));
      if (rCmp != 0) return rCmp;
      return _hpAsInt(b['reviews_count'])
          .compareTo(_hpAsInt(a['reviews_count']));
    });
    return list.take(8).toList();
  }

  Widget _coverImage(
    Map<String, dynamic> book, {
    double? width,
    double? height,
    double radius = 12,
    double iconSize = 36,
  }) {
    final url =
        _hpResolveUrl(widget.baseUrl, (book['cover_url'] ?? '').toString());
    Widget fallback() => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [_hpOrange, _hpDeepOrange],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Icon(Icons.menu_book_rounded,
              color: Colors.white, size: iconSize),
        );

    if (url.isEmpty) return fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback(),
      ),
    );
  }

  Widget _buildLogo() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Image.asset(
        'assets/logo.png',
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_hpOrange, _hpDeepOrange]),
            borderRadius: BorderRadius.circular(9),
          ),
          child: const Icon(Icons.menu_book_rounded,
              color: Colors.white, size: 19),
        ),
      ),
    );
  }

  Widget _buildGreetingHeader() {
    final loggedIn = widget.isLoggedIn();
    final firstName = loggedIn
        ? widget.fullName().trim().split(RegExp(r'\s+')).first
        : 'Kitobxon';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'Salom, $firstName!',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (loggedIn && widget.isPremium()) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.verified, color: Colors.amber, size: 20),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Bugun qaysi kitobni mutolaa qilamiz?',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildContinueCard() {
    final book = _continueBook;
    if (book == null) return const SizedBox.shrink();

    final lastRead = (book['last_read_part_title'] ?? '').toString();
    final lastAudio = (book['last_listened_part_title'] ?? '').toString();
    final subtitle = lastRead.isNotEmpty
        ? 'O‘qilgan: $lastRead'
        : (lastAudio.isNotEmpty
            ? 'Audio: $lastAudio'
            : (book['author'] ?? '').toString());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Davom ettirish',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: _hpOrange.withValues(alpha: 0.45)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              await widget.onOpenBook(context, book);
              _loadAll();
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _coverImage(book,
                      width: 52, height: 72, radius: 10, iconSize: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (book['title'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5, color: Colors.grey.shade400),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      gradient:
                          LinearGradient(colors: [_hpOrange, _hpDeepOrange]),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        color: Colors.white, size: 22),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildTournamentBanner() {
    final t = _featuredTournament;
    final isLive = t != null && t['phase'] == 'live';
    final isUpcoming = t != null && t['phase'] == 'upcoming';

    return InkWell(
      onTap: widget.onOpenTournament,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isLive
                ? const [Color(0xFFD84315), _hpOrange]
                : const [_hpDeepOrange, _hpOrange],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: _hpOrange.withValues(alpha: 0.3),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isLive || isUpcoming)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isLive ? Icons.sensors : Icons.schedule,
                                size: 13,
                                color: isLive
                                    ? Colors.lightGreenAccent
                                    : Colors.amberAccent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isLive ? 'JONLI TURNIR' : 'TEZ ORADA',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if ((isLive || isUpcoming) && _tournamentSecLeft > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          _hpFormatTimer(_tournamentSecLeft),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (isLive || isUpcoming) const SizedBox(height: 8),
                  Text(
                    t != null
                        ? (t['title'] ?? 'Pro Kitobxonlar Turniri').toString()
                        : 'Pro Kitobxonlar Turniri',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (t != null && (t['prize'] ?? '').toString().isNotEmpty)
                        ? 'Sovrin: ${t['prize']} • Qatnashish uchun bosing'
                        : 'Musobaqalarda qatnashing, shohsupaga chiqing va sovrinlar yutib oling!',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Icon(Icons.emoji_events, color: Colors.white, size: 46),
          ],
        ),
      ),
    );
  }

  Widget _buildPopularCarousel() {
    final popular = _popularBooks;
    if (popular.isEmpty ||
        _searchCtrl.text.trim().isNotEmpty ||
        _selectedCategory != 'Barchasi') {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ommabop kitoblar',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 222,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: popular.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final b = _hpAsMap(popular[i]);
              final rating = _hpAsDouble(b['avg_rating']);
              final reviews = _hpAsInt(b['reviews_count']);
              return SizedBox(
                width: 132,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    await widget.onOpenBook(context, b);
                    _loadAll();
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          _coverImage(b,
                              width: 132,
                              height: 162,
                              radius: 14,
                              iconSize: 44),
                          if (reviews > 0)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.star_rounded,
                                        color: Colors.amber, size: 13),
                                    const SizedBox(width: 2),
                                    Text(
                                      rating.toStringAsFixed(1),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (b['title'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      Text(
                        (b['author'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.grey.shade500, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _buildBookGridCard(Map<String, dynamic> book) {
    final partsCount = _hpAsInt(book['parts_count']);
    final avgRating = _hpAsDouble(book['avg_rating']);
    final reviewsCount = _hpAsInt(book['reviews_count']);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () async {
          await widget.onOpenBook(context, book);
          _loadAll();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _coverImage(book, radius: 0, iconSize: 48),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        (book['category'] ?? 'Umumiy').toString(),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  if (reviewsCount > 0)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded,
                                color: Colors.amber, size: 12),
                            const SizedBox(width: 2),
                            Text(
                              avgRating.toStringAsFixed(1),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (book['title'] ?? 'Nomsiz kitob').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    (book['author'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.layers_outlined,
                          size: 13, color: _hpOrange),
                      const SizedBox(width: 4),
                      Text(
                        '$partsCount qism',
                        style: const TextStyle(
                            fontSize: 11.5,
                            color: _hpOrange,
                            fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      const Icon(Icons.headphones_rounded,
                          size: 14, color: Colors.grey),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final streak = widget.streakDays();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            _buildLogo(),
            const SizedBox(width: 10),
            const Text('Mutolaaxona',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (widget.isLoggedIn() && streak > 0)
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
            icon: Icon(widget.isDarkMode
                ? Icons.light_mode
                : Icons.dark_mode_outlined),
            onPressed: widget.onToggleTheme,
          ),
          IconButton(
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
            onPressed: _loadAll,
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
              : RefreshIndicator(
                  onRefresh: _loadAll,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _buildGreetingHeader(),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(_applyFilters),
                        decoration: InputDecoration(
                          hintText: 'Kitob, muallif yoki toifa qidirish...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(_applyFilters);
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
                      const SizedBox(height: 14),
                      _buildContinueCard(),
                      _buildTournamentBanner(),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _categories.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final cat = _categories[i];
                            final selected = _selectedCategory == cat;
                            return ChoiceChip(
                              label: Text(cat),
                              selected: selected,
                              selectedColor: _hpOrange.withValues(alpha: 0.25),
                              onSelected: (_) {
                                setState(() {
                                  _selectedCategory = cat;
                                  _applyFilters();
                                });
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                      _buildPopularCarousel(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _selectedCategory == 'Barchasi'
                                ? 'Barcha kitoblar'
                                : _selectedCategory,
                            style: const TextStyle(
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
                            child: Text('Bu bo‘limda kitob topilmadi.'),
                          ),
                        )
                      else
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 210,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: 0.62,
                          ),
                          itemCount: _filteredBooks.length,
                          itemBuilder: (_, i) =>
                              _buildBookGridCard(_hpAsMap(_filteredBooks[i])),
                        ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
    );
  }
}
