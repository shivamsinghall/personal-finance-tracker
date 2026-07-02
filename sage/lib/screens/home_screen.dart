import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme.dart';
import '../main.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

/// Indian number format: ₹1,24,800
String fmtAmount(double v) {
  final s = v.toInt().toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  final rest = s.substring(0, s.length - 3);
  final groups = <String>[];
  for (var i = rest.length; i > 0; i -= 2) {
    groups.insert(0, rest.substring(i < 2 ? 0 : i - 2, i));
  }
  return '₹${groups.join(',')},$last3';
}

/// Space Grotesk for clean tabular financial figures.
TextStyle numStyle(double size, FontWeight weight, Color color) =>
    GoogleFonts.spaceGrotesk(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: size > 28 ? -1.5 : -0.3,
      color: color,
    );

/// Progress bar colour: green below 50%, amber 50–80%, red above 80%.
Color _progressColor(double pct, Color primary) {
  if (pct < 0.5) return primary;
  if (pct < 0.8) return SageColors.warning;
  return SageColors.error;
}

// ─── User helpers ─────────────────────────────────────────────────────────────

String get _userName {
  final meta = supabase.auth.currentUser?.userMetadata;
  final first = meta?['first_name'] as String?;
  if (first != null && first.isNotEmpty) return first;
  final email = supabase.auth.currentUser?.email ?? '';
  return email.split('@').first;
}

String get _userInitial =>
    _userName.isNotEmpty ? _userName[0].toUpperCase() : '?';

// ─── Category → icon ──────────────────────────────────────────────────────────

IconData _categoryIcon(String? category, String type) {
  if (type == 'credit') return Icons.arrow_downward_rounded;
  switch ((category ?? '').toLowerCase()) {
    case 'food':
      return Icons.fastfood_outlined;
    case 'travel':
      return Icons.directions_car_outlined;
    case 'shopping':
      return Icons.shopping_bag_outlined;
    case 'entertainment':
      return Icons.movie_outlined;
    case 'health':
      return Icons.local_hospital_outlined;
    case 'utilities':
      return Icons.bolt_outlined;
    default:
      return Icons.receipt_outlined;
  }
}

// ─── Date helpers ─────────────────────────────────────────────────────────────

String _isoStart(DateTime m) =>
    '${m.year}-${m.month.toString().padLeft(2, '0')}-01';

String _isoEnd(DateTime m) {
  final last = DateTime(m.year, m.month + 1, 0);
  return '${last.year}-${last.month.toString().padLeft(2, '0')}-'
      '${last.day.toString().padLeft(2, '0')}';
}

String _shortDate(String? iso) {
  if (iso == null) return '';
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  const mo = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${mo[d.month - 1]}';
}

// ─── Screen ───────────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _monthOffset = 0;
  bool _isLoading = true;
  bool _hasData = false;
  bool _hasError = false; // a query failed — distinct from "no data yet"

  // Real data from Supabase
  // Each CC entry: {bank, credit_limit, spent, payment_due_date, total_amount_due}
  List<Map<String, dynamic>> _ccData = [];
  // Each savings entry: {bank, current_balance, spent, nickname}
  List<Map<String, dynamic>> _savingsData = [];
  // Raw transaction rows for recent list
  List<Map<String, dynamic>> _recentTxns = [];
  double _prevMonthSpend = 0;
  double _totalCredit = 0; // credits this month (salary, cashback…)

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  // ── Lifecycle ────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // ── Data loading ─────────────────────────────────────────────────────────────

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _hasData = false;
          });
        }
        return;
      }

      final month = _selectedMonth;
      final startStr = _isoStart(month);
      final endStr = _isoEnd(month);
      final prevMonth = DateTime(month.year, month.month - 1);
      final prevStartStr = _isoStart(prevMonth);
      final prevEndStr = _isoEnd(prevMonth);

      // All queries in parallel
      final results = await Future.wait([
        // [0] All transactions this month
        supabase
            .from('transactions')
            .select(
              'bank, account_type, amount, type, description, merchant, date, category',
            )
            .eq('user_id', uid)
            .gte('date', startStr)
            .lte('date', endStr),

        // [1] Previous month debits (for % delta)
        supabase
            .from('transactions')
            .select('amount')
            .eq('user_id', uid)
            .eq('type', 'debit')
            .gte('date', prevStartStr)
            .lte('date', prevEndStr),

        // [2] Latest CC statement per bank (credit_limit, due date)
        supabase
            .from('statement_summaries')
            .select(
              'bank, credit_limit, payment_due_date, total_amount_due, billing_period_end',
            )
            .eq('user_id', uid)
            .eq('account_type', 'credit_card')
            .order('billing_period_end', ascending: false),

        // [3] Latest savings statement per bank (closing_balance from parser)
        supabase
            .from('statement_summaries')
            .select('bank, billing_period_end, closing_balance')
            .eq('user_id', uid)
            .eq('account_type', 'savings')
            .order('billing_period_end', ascending: false),

        // [4] 5 most recent transactions (for recent list)
        supabase
            .from('transactions')
            .select(
              'bank, account_type, amount, type, description, merchant, date, category',
            )
            .eq('user_id', uid)
            .order('date', ascending: false)
            .limit(5),
      ]);

      if (!mounted) return;

      final allTxns = List<Map<String, dynamic>>.from(results[0] as List);
      final prevTxns = List<Map<String, dynamic>>.from(results[1] as List);
      final stmts = List<Map<String, dynamic>>.from(results[2] as List);
      final savingsStmts = List<Map<String, dynamic>>.from(results[3] as List);
      final recentRaw = List<Map<String, dynamic>>.from(results[4] as List);

      // ── CC data ────────────────────────────────────────────────────────────
      // One row per bank — take the latest statement (already ordered desc)
      final Map<String, Map<String, dynamic>> latestStmt = {};
      for (final s in stmts) {
        latestStmt.putIfAbsent(s['bank'] as String, () => s);
      }

      // Spend this month per CC bank
      final Map<String, double> ccSpent = {};
      for (final t in allTxns) {
        if (t['account_type'] == 'credit_card' && t['type'] == 'debit') {
          final b = t['bank'] as String;
          ccSpent[b] = (ccSpent[b] ?? 0) + (t['amount'] as num).toDouble();
        }
      }

      final ccData = latestStmt.entries
          .map(
            (e) => {
              'bank': e.key,
              'credit_limit':
                  (e.value['credit_limit'] as num?)?.toDouble() ?? 0.0,
              'spent': ccSpent[e.key] ?? 0.0,
              'payment_due_date': e.value['payment_due_date'],
              'total_amount_due':
                  (e.value['total_amount_due'] as num?)?.toDouble() ?? 0.0,
            },
          )
          .toList();

      // ── Savings data ───────────────────────────────────────────────────────
      // Deduplicate by bank — putIfAbsent keeps only the first (latest, since
      // query is ordered desc). Balance is 0 for now; will be real once CLI
      // starts populating the accounts table.
      final Map<String, Map<String, dynamic>> latestSavStmt = {};
      for (final s in savingsStmts) {
        latestSavStmt.putIfAbsent(s['bank'] as String, () => s);
      }

      // Debit spend this month per savings bank
      final Map<String, double> savSpent = {};
      for (final t in allTxns) {
        if (t['account_type'] == 'savings' && t['type'] == 'debit') {
          final b = t['bank'] as String;
          savSpent[b] = (savSpent[b] ?? 0) + (t['amount'] as num).toDouble();
        }
      }

      final savingsData = latestSavStmt.entries
          .map(
            (e) => {
              'bank': e.key,
              'current_balance':
                  (e.value['closing_balance'] as num?)?.toDouble() ?? 0.0,
              'spent': savSpent[e.key] ?? 0.0,
              'nickname': null,
            },
          )
          .toList();

      // ── Totals ─────────────────────────────────────────────────────────────
      double totalCredit = 0;
      for (final t in allTxns) {
        if (t['type'] == 'credit') {
          totalCredit += (t['amount'] as num).toDouble();
        }
      }

      final prevSpend = prevTxns.fold<double>(
        0.0,
        (s, t) => s + (t['amount'] as num).toDouble(),
      );

      setState(() {
        _ccData = ccData;
        _savingsData = savingsData;
        _recentTxns = recentRaw;
        _prevMonthSpend = prevSpend;
        _totalCredit = totalCredit;
        _hasData =
            ccData.isNotEmpty || savingsData.isNotEmpty || recentRaw.isNotEmpty;
        _isLoading = false;
      });
    } catch (e) {
      // Surface the failure as an error state (not a misleading "no data"),
      // and log it so it's diagnosable. No transaction data is logged.
      debugPrint('HomeScreen._loadData failed: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  // ── Computed ─────────────────────────────────────────────────────────────────

  DateTime get _selectedMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month + _monthOffset);
  }

  String get _monthLabel {
    final m = _selectedMonth;
    return '${_months[m.month - 1]} ${m.year}';
  }

  String get _prevMonthLabel =>
      _months[DateTime(_selectedMonth.year, _selectedMonth.month - 1).month -
          1];

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 4) return 'Up late';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  double get _totalSpend {
    double t = 0;
    for (final cc in _ccData) t += (cc['spent'] as double);
    for (final s in _savingsData) t += (s['spent'] as double);
    return t;
  }

  double get _netThisMonth => _totalCredit - _totalSpend;

  double get _spendDeltaPct {
    if (_prevMonthSpend == 0) return 0;
    return ((_totalSpend - _prevMonthSpend) / _prevMonthSpend * 100).abs();
  }

  bool get _spendUp => _totalSpend >= _prevMonthSpend;

  /// Nearest CC with due date within the next 10 days, or null.
  Map<String, dynamic>? get _nearestDueCc {
    final now = DateTime.now();
    Map<String, dynamic>? nearest;
    int nearestDays = 999;
    for (final cc in _ccData) {
      final d = DateTime.tryParse(cc['payment_due_date'] as String? ?? '');
      if (d == null) continue;
      final days = d.difference(now).inDays;
      if (days >= 0 && days <= 10 && days < nearestDays) {
        nearestDays = days;
        nearest = {...cc, 'days_until_due': days};
      }
    }
    return nearest;
  }

  // ── Actions ──────────────────────────────────────────────────────────────────

  void _changeMonth(int delta) {
    setState(() => _monthOffset += delta);
    _loadData();
  }

  // ── Build ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _PageColors.of(isDark);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: colors.primary,
        backgroundColor: colors.surface,
        onRefresh: _loadData,
        child: _isLoading
            ? _LoadingView(colors: colors)
            : _hasError
            ? _ErrorView(colors: colors, onRetry: _loadData)
            : !_hasData
            ? _EmptyView(colors: colors)
            : _ContentView(
                colors: colors,
                monthOffset: _monthOffset,
                monthLabel: _monthLabel,
                prevMonthLabel: _prevMonthLabel,
                greeting: _greeting,
                totalSpend: _totalSpend,
                netThisMonth: _netThisMonth,
                spendDelta: _spendDeltaPct,
                spendUp: _spendUp,
                ccData: _ccData,
                savingsData: _savingsData,
                recentTxns: _recentTxns,
                nearestDueCc: _nearestDueCc,
                onPrev: () => _changeMonth(-1),
                onNext: _monthOffset < 0 ? () => _changeMonth(1) : null,
                onPickMonth: _showMonthPicker,
              ),
      ),
    );
  }

  void _showMonthPicker() {
    final now = DateTime.now();
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SageDimens.radiusXL),
        ),
      ),
      builder: (ctx) {
        final c = _PageColors.of(Theme.of(ctx).brightness == Brightness.dark);
        return Container(
          color: c.surface,
          padding: const EdgeInsets.fromLTRB(
            SageDimens.xl,
            SageDimens.md,
            SageDimens.xl,
            SageDimens.section,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: SageDimens.lg),
              Text(
                'Select Month',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: SageDimens.md),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  childAspectRatio: 2.2,
                  crossAxisSpacing: SageDimens.xs,
                  mainAxisSpacing: SageDimens.xs,
                ),
                itemCount: 12,
                itemBuilder: (ctx, i) {
                  final offset = -(11 - i);
                  final t = DateTime(now.year, now.month + offset);
                  final label =
                      "${_months[t.month - 1]} '${t.year.toString().substring(2)}";
                  final sel = offset == _monthOffset;
                  return GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      _changeMonth(offset - _monthOffset);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel
                            ? c.primary.withValues(alpha: 0.15)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          SageDimens.radiusSM,
                        ),
                        border: Border.all(color: sel ? c.primary : c.border),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                          color: sel
                              ? c.primary
                              : c.textPrimary.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Loading view ─────────────────────────────────────────────────────────────

class _LoadingView extends StatelessWidget {
  const _LoadingView({required this.colors});
  final _PageColors colors;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        SageDimens.lg,
        SageDimens.md,
        SageDimens.lg,
        SageDimens.section,
      ),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        Row(
          children: [
            _Skeleton(width: 48, height: 24, colors: colors),
            const Spacer(),
            _Skeleton(width: 24, height: 24, radius: 12, colors: colors),
            const SizedBox(width: SageDimens.xs),
            _Skeleton(width: 36, height: 36, radius: 18, colors: colors),
          ],
        ),
        const SizedBox(height: SageDimens.xl),
        _Skeleton(
          width: double.infinity,
          height: 110,
          radius: SageDimens.radiusXL,
          colors: colors,
        ),
        const SizedBox(height: SageDimens.xxl),
        _Skeleton(width: 80, height: 12, colors: colors),
        const SizedBox(height: SageDimens.sm),
        _Skeleton(
          width: double.infinity,
          height: SageDimens.accountCardHeight,
          radius: SageDimens.radiusXL,
          colors: colors,
        ),
        const SizedBox(height: SageDimens.xxl),
        _Skeleton(width: 80, height: 12, colors: colors),
        const SizedBox(height: SageDimens.sm),
        _Skeleton(
          width: double.infinity,
          height: 220,
          radius: SageDimens.radiusXL,
          colors: colors,
        ),
      ],
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton({
    required this.width,
    required this.height,
    required this.colors,
    this.radius = 8,
  });
  final double width, height, radius;
  final _PageColors colors;

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween(
      begin: 0.4,
      end: 0.9,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: widget.colors.border.withValues(alpha: _anim.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

// ─── Empty view ───────────────────────────────────────────────────────────────

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.colors});
  final _PageColors colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SageDimens.section),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(SageDimens.radiusXL),
              ),
              child: Icon(
                Icons.upload_file_outlined,
                size: 32,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: SageDimens.lg),
            Text(
              'No data yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: SageDimens.xs),
            Text(
              'Import your first bank statement\nto get started.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Error view ───────────────────────────────────────────────────────────────
// Shown when a Supabase query throws. Distinct from _EmptyView ("no data yet")
// so a connection/permission failure isn't mistaken for an empty account.

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.colors, required this.onRetry});
  final _PageColors colors;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SageDimens.section),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: SageColors.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(SageDimens.radiusXL),
              ),
              child: const Icon(
                Icons.cloud_off_rounded,
                size: 32,
                color: SageColors.error,
              ),
            ),
            const SizedBox(height: SageDimens.lg),
            Text(
              'Couldn\'t load your data',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: SageDimens.xs),
            Text(
              'Check your connection and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.5, color: colors.textMuted),
            ),
            const SizedBox(height: SageDimens.lg),
            GestureDetector(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SageDimens.xl,
                  vertical: SageDimens.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Content view ─────────────────────────────────────────────────────────────

class _ContentView extends StatelessWidget {
  const _ContentView({
    required this.colors,
    required this.monthOffset,
    required this.monthLabel,
    required this.prevMonthLabel,
    required this.greeting,
    required this.totalSpend,
    required this.netThisMonth,
    required this.spendDelta,
    required this.spendUp,
    required this.ccData,
    required this.savingsData,
    required this.recentTxns,
    required this.nearestDueCc,
    required this.onPrev,
    required this.onPickMonth,
    this.onNext,
  });

  final _PageColors colors;
  final int monthOffset;
  final String monthLabel, prevMonthLabel, greeting;
  final double totalSpend, netThisMonth, spendDelta;
  final bool spendUp;
  final List<Map<String, dynamic>> ccData, savingsData, recentTxns;
  final Map<String, dynamic>? nearestDueCc;
  final VoidCallback onPrev, onPickMonth;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: SageDimens.section),
      children: [
        // ── Top bar ──────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SageDimens.lg,
            SageDimens.md,
            SageDimens.lg,
            0,
          ),
          child: Row(
            children: [
              Text(
                'sage',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: colors.primary,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(
                  Icons.notifications_outlined,
                  color: colors.textSecondary,
                  size: 22,
                ),
                onPressed: () {},
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: SageDimens.xs),
              CircleAvatar(
                radius: SageDimens.avatarRadius,
                backgroundColor: colors.primary.withValues(alpha: 0.15),
                child: Text(
                  _userInitial,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── Greeting ─────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SageDimens.lg,
            SageDimens.md,
            SageDimens.lg,
            0,
          ),
          child: Text(
            '$greeting, $_userName',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
            ),
          ),
        ),

        const SizedBox(height: SageDimens.sm),

        // ── Summary card ──────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: _SummaryCard(
            colors: colors,
            totalSpend: totalSpend,
            netThisMonth: netThisMonth,
            spendDelta: spendDelta,
            spendUp: spendUp,
            prevMonthLabel: prevMonthLabel,
            monthLabel: monthLabel,
            monthOffset: monthOffset,
            canGoNext: onNext != null,
            onPrev: onPrev,
            onNext: onNext ?? () {},
            onPickMonth: onPickMonth,
          ),
        ),

        const SizedBox(height: SageDimens.xxl),

        // ── Account slider ────────────────────────────────────────────────────
        _AccountSlider(
          colors: colors,
          ccData: ccData,
          savingsData: savingsData,
        ),

        const SizedBox(height: SageDimens.xxl),

        // ── Bill alert (only shown when a due date is within 10 days) ─────────
        if (nearestDueCc != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
            child: _BillAlertBanner(
              isDark: colors.surface == SageColors.darkSurface,
              nearestDueCc: nearestDueCc!,
            ),
          ),
          const SizedBox(height: SageDimens.xxl),
        ],

        // ── Recent ────────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'RECENT',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: colors.textMuted,
                ),
              ),
              GestureDetector(
                onTap: () {}, // TODO: switch to Transactions tab
                child: Text(
                  'See all',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SageDimens.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: _RecentTransactions(colors: colors, txns: recentTxns),
        ),
      ],
    );
  }
}

// ─── Theme color bundle ───────────────────────────────────────────────────────

class _PageColors {
  const _PageColors({
    required this.surface,
    required this.surfaceLow,
    required this.border,
    required this.primary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
  });
  final Color surface, surfaceLow, border, primary;
  final Color textPrimary, textSecondary, textMuted;

  factory _PageColors.of(bool isDark) => isDark
      ? const _PageColors(
          surface: SageColors.darkSurface,
          surfaceLow: SageColors.darkSurfaceLow,
          border: SageColors.darkBorder,
          primary: SageColors.darkPrimary,
          textPrimary: SageColors.darkTextPrimary,
          textSecondary: SageColors.darkTextSecondary,
          textMuted: SageColors.darkTextMuted,
        )
      : const _PageColors(
          surface: SageColors.surface,
          surfaceLow: SageColors.surfaceLow,
          border: SageColors.border,
          primary: SageColors.primary,
          textPrimary: SageColors.textPrimary,
          textSecondary: SageColors.textSecondary,
          textMuted: SageColors.textMuted,
        );
}

// ─── Summary card ─────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.colors,
    required this.totalSpend,
    required this.netThisMonth,
    required this.spendDelta,
    required this.spendUp,
    required this.prevMonthLabel,
    required this.monthLabel,
    required this.monthOffset,
    required this.canGoNext,
    required this.onPrev,
    required this.onNext,
    required this.onPickMonth,
  });

  final _PageColors colors;
  final double totalSpend, netThisMonth, spendDelta;
  final bool spendUp, canGoNext;
  final String prevMonthLabel, monthLabel;
  final int monthOffset;
  final VoidCallback onPrev, onNext, onPickMonth;

  @override
  Widget build(BuildContext context) {
    final deltaColor = spendUp ? SageColors.error : colors.primary;
    final deltaIcon = spendUp
        ? Icons.arrow_upward_rounded
        : Icons.arrow_downward_rounded;
    // Net color tracks spend direction vs last month:
    // spent less → green (good), spent more → red (bad)
    final netColor = spendUp ? SageColors.error : colors.primary;

    return Container(
      padding: const EdgeInsets.all(SageDimens.cardPadding),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SageDimens.radiusXL),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left — spend + net
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Spends',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.08),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Align(
                    key: ValueKey(monthOffset),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      fmtAmount(totalSpend),
                      style: numStyle(
                        SageLayout.heroFontSize(context),
                        FontWeight.w700,
                        colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                if (spendDelta > 0)
                  Row(
                    children: [
                      Icon(deltaIcon, size: 13, color: deltaColor),
                      const SizedBox(width: 3),
                      Text(
                        '${spendDelta.toStringAsFixed(0)}% vs $prevMonthLabel',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: deltaColor,
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    'No data for $prevMonthLabel',
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                const SizedBox(height: 10),
                Divider(color: colors.border, thickness: 1, height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Net  ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                    Text(
                      '${netThisMonth >= 0 ? '+' : ''}${fmtAmount(netThisMonth)}',
                      style: numStyle(14, FontWeight.w700, netColor),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Right — month selector
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: onPickMonth,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SageDimens.sm,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(
                      SageDimens.radiusSM + 2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        monthLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: SageDimens.sm - 2),
              Row(
                children: [
                  _ArrowButton(
                    icon: Icons.chevron_left_rounded,
                    color: colors.textMuted,
                    surfaceLow: colors.surfaceLow,
                    onTap: onPrev,
                  ),
                  const SizedBox(width: SageDimens.xs),
                  _ArrowButton(
                    icon: Icons.chevron_right_rounded,
                    color: canGoNext
                        ? colors.textMuted
                        : colors.textMuted.withValues(alpha: 0.25),
                    surfaceLow: colors.surfaceLow,
                    onTap: canGoNext ? onNext : null,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon,
    required this.color,
    required this.surfaceLow,
    required this.onTap,
  });
  final IconData icon;
  final Color color, surfaceLow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: surfaceLow,
          borderRadius: BorderRadius.circular(SageDimens.radiusSM),
        ),
        child: Icon(icon, size: 18, color: color),
      ),
    );
  }
}

// ─── Account slider ───────────────────────────────────────────────────────────

class _AccountSlider extends StatefulWidget {
  const _AccountSlider({
    required this.colors,
    required this.ccData,
    required this.savingsData,
  });
  final _PageColors colors;
  final List<Map<String, dynamic>> ccData, savingsData;

  @override
  State<_AccountSlider> createState() => _AccountSliderState();
}

class _AccountSliderState extends State<_AccountSlider> {
  late final PageController _ctrl;
  int _page = 0;

  int get _count =>
      (widget.ccData.isNotEmpty ? 1 : 0) +
      (widget.savingsData.isNotEmpty ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: SageDimens.cardViewportFraction);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      if (widget.ccData.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.xs),
          child: _ConsolidatedCCCard(
            colors: widget.colors,
            ccData: widget.ccData,
          ),
        ),
      if (widget.savingsData.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.xs),
          child: _ConsolidatedSavingsCard(
            colors: widget.colors,
            savingsData: widget.savingsData,
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ACCOUNTS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: widget.colors.textMuted,
                ),
              ),
              if (_count > 1)
                Row(
                  children: List.generate(_count, (i) {
                    final active = i == _page;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(left: 4),
                      width: active ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: active
                            ? widget.colors.primary
                            : widget.colors.border,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    );
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: SageDimens.sm),
        SizedBox(
          height: SageLayout.accountCardHeight(context),
          child: PageView(
            controller: _ctrl,
            onPageChanged: (i) => setState(() => _page = i),
            children: pages,
          ),
        ),
      ],
    );
  }
}

// ─── Consolidated CC card ─────────────────────────────────────────────────────

class _ConsolidatedCCCard extends StatelessWidget {
  const _ConsolidatedCCCard({required this.colors, required this.ccData});
  final _PageColors colors;
  final List<Map<String, dynamic>> ccData;

  @override
  Widget build(BuildContext context) {
    final totalSpent = ccData.fold(0.0, (s, c) => s + (c['spent'] as double));
    final totalLimit = ccData.fold(
      0.0,
      (s, c) => s + (c['credit_limit'] as double),
    );
    final pct = totalLimit > 0
        ? (totalSpent / totalLimit).clamp(0.0, 1.0)
        : 0.0;
    final barColor = _progressColor(pct, colors.primary);

    return GestureDetector(
      onTap: () => HapticFeedback.selectionClick(),
      child: Container(
        padding: const EdgeInsets.all(SageDimens.cardPadding),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(SageDimens.radiusXL),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Credit',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: colors.textMuted,
                  ),
                ),
                _Pill(
                  label: '${ccData.length} card${ccData.length > 1 ? 's' : ''}',
                  color: colors.primary,
                ),
              ],
            ),
            const SizedBox(height: SageDimens.xs),
            Text(
              fmtAmount(totalSpent),
              style: numStyle(
                SageDimens.fontCardAmount,
                FontWeight.w700,
                colors.textPrimary,
              ),
            ),
            Text(
              'spent',
              style: TextStyle(fontSize: 11, color: colors.textMuted),
            ),
            const Spacer(),
            if (totalLimit > 0) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(
                  SageDimens.progressBarHeight,
                ),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: SageDimens.progressBarHeight,
                  backgroundColor: colors.border,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'of ${fmtAmount(totalLimit)}',
                    style: TextStyle(fontSize: 10, color: colors.textMuted),
                  ),
                  Text(
                    '${(pct * 100).toStringAsFixed(0)}% used',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: barColor,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Consolidated savings card ────────────────────────────────────────────────

class _ConsolidatedSavingsCard extends StatefulWidget {
  const _ConsolidatedSavingsCard({
    required this.colors,
    required this.savingsData,
  });
  final _PageColors colors;
  final List<Map<String, dynamic>> savingsData;

  @override
  State<_ConsolidatedSavingsCard> createState() =>
      _ConsolidatedSavingsCardState();
}

class _ConsolidatedSavingsCardState extends State<_ConsolidatedSavingsCard> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final totalBal = widget.savingsData.fold(
      0.0,
      (s, a) => s + (a['current_balance'] as double),
    );
    final totalSpent = widget.savingsData.fold(
      0.0,
      (s, a) => s + (a['spent'] as double),
    );
    final count = widget.savingsData.length;

    return GestureDetector(
      onTap: () => HapticFeedback.selectionClick(),
      child: Container(
        padding: const EdgeInsets.all(SageDimens.cardPadding),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(SageDimens.radiusXL),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Savings',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: c.textMuted,
                  ),
                ),
                _Pill(
                  label: '$count acct${count > 1 ? 's' : ''}',
                  color: c.primary,
                ),
              ],
            ),
            const SizedBox(height: SageDimens.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Align(
                      key: ValueKey(_revealed),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _revealed ? fmtAmount(totalBal) : '₹ ••,•••',
                        style: numStyle(
                          SageDimens.fontCardAmount,
                          FontWeight.w700,
                          _revealed
                              ? c.textPrimary
                              : c.textPrimary.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _revealed = !_revealed);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(SageDimens.radiusSM),
                    ),
                    child: Icon(
                      _revealed
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 16,
                      color: c.primary,
                    ),
                  ),
                ),
              ],
            ),
            Text('balance', style: TextStyle(fontSize: 11, color: c.textMuted)),
            const Spacer(),
            Text(
              '${fmtAmount(totalSpent)} spent this month',
              style: TextStyle(fontSize: 10, color: c.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Pill badge ───────────────────────────────────────────────────────────────

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(SageDimens.radiusSM),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ─── Bill alert ───────────────────────────────────────────────────────────────

class _BillAlertBanner extends StatelessWidget {
  const _BillAlertBanner({required this.isDark, required this.nearestDueCc});
  final bool isDark;
  final Map<String, dynamic> nearestDueCc;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? SageColors.darkWarningSurface : SageColors.warningSurface;
    final bdr = isDark ? SageColors.darkWarningBorder : SageColors.warningBorder;
    final fg = isDark ? SageColors.darkWarningText : SageColors.warningText;

    final bank = (nearestDueCc['bank'] as String).toUpperCase();
    final days = nearestDueCc['days_until_due'] as int;
    final due = nearestDueCc['total_amount_due'] as double;
    final dueLabel = days == 0
        ? 'due today'
        : days == 1
        ? 'due tomorrow'
        : 'due in $days days';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SageDimens.md,
        vertical: SageDimens.sm,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SageDimens.radiusLG),
        border: Border.all(color: bdr),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: fg, size: 18),
          const SizedBox(width: SageDimens.sm - 2),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(fontSize: 13, color: fg),
                children: [
                  TextSpan(
                    text: '$bank bill $dueLabel. ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: '${fmtAmount(due)} outstanding.'),
                ],
              ),
            ),
          ),
          const SizedBox(width: SageDimens.xs),
          Icon(Icons.chevron_right_rounded, color: fg, size: 18),
        ],
      ),
    );
  }
}

// ─── Recent transactions ──────────────────────────────────────────────────────

class _RecentTransactions extends StatelessWidget {
  const _RecentTransactions({required this.colors, required this.txns});
  final _PageColors colors;
  final List<Map<String, dynamic>> txns;

  String _displayName(Map<String, dynamic> t) {
    final merchant = t['merchant'] as String?;
    if (merchant != null && merchant.isNotEmpty) return merchant;
    final desc = t['description'] as String? ?? '';
    return desc.length > 28 ? '${desc.substring(0, 28)}…' : desc;
  }

  String _displayAmount(Map<String, dynamic> t) {
    final amount = (t['amount'] as num).toDouble();
    final prefix = t['type'] == 'credit' ? '+' : '−';
    return '$prefix${fmtAmount(amount)}';
  }

  @override
  Widget build(BuildContext context) {
    if (txns.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(SageDimens.lg),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(SageDimens.radiusXL),
          border: Border.all(color: colors.border),
        ),
        child: Center(
          child: Text(
            'No transactions yet',
            style: TextStyle(fontSize: 13, color: colors.textMuted),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SageDimens.radiusXL),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: List.generate(txns.length, (i) {
          final t = txns[i];
          final isIncome = t['type'] == 'credit';
          final amountColor = isIncome ? colors.primary : colors.textPrimary;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SageDimens.md,
                  vertical: SageDimens.sm + 2,
                ),
                child: Row(
                  children: [
                    Container(
                      width: SageDimens.iconBoxSize,
                      height: SageDimens.iconBoxSize,
                      decoration: BoxDecoration(
                        color: colors.surfaceLow,
                        borderRadius: BorderRadius.circular(
                          SageDimens.iconBoxRadius,
                        ),
                      ),
                      child: Icon(
                        _categoryIcon(
                          t['category'] as String?,
                          t['type'] as String,
                        ),
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SageDimens.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayName(t),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            t['category'] as String? ?? 'Uncategorised',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _displayAmount(t),
                          style: numStyle(
                            SageDimens.fontListAmount,
                            FontWeight.w600,
                            amountColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _shortDate(t['date'] as String?),
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (i < txns.length - 1)
                Divider(
                  color: colors.border,
                  thickness: 1,
                  height: 1,
                  indent:
                      SageDimens.md + SageDimens.iconBoxSize + SageDimens.sm,
                ),
            ],
          );
        }),
      ),
    );
  }
}
