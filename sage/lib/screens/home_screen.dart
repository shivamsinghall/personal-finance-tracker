import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme.dart';
import '../main.dart';

// ─── Mock data (replaced with Supabase later) ─────────────────────────────────

class _CCAccount {
  const _CCAccount({
    required this.bank, required this.cardName, required this.color,
    required this.spent, required this.limit, required this.dueDate,
  });
  final String bank, cardName, dueDate;
  final Color color;
  final double spent, limit;
}

class _SavingsAccount {
  const _SavingsAccount({
    required this.bank, required this.balance, required this.spent,
  });
  final String bank;
  final double balance, spent;
}

// Mock values — will come from Supabase queries
const _ccAccounts = [
  _CCAccount(bank: 'HDFC', cardName: 'Millenia', color: Color(0xFF1A6B3A),
      spent: 18240, limit: 300000, dueDate: 'Jul 5'),
  _CCAccount(bank: 'IDFC', cardName: 'Wealth', color: Color(0xFF8B3A62),
      spent: 12600, limit: 500000, dueDate: 'Jul 8'),
];
const _savingsAccounts = [
  _SavingsAccount(bank: 'SBI', balance: 124800, spent: 7580),
];

// Real user from Supabase auth session
String get _userName {
  final meta = supabase.auth.currentUser?.userMetadata;
  final first = meta?['first_name'] as String?;
  if (first != null && first.isNotEmpty) return first;
  // Fallback: use the part before @ in the email
  final email = supabase.auth.currentUser?.email ?? '';
  return email.split('@').first;
}

String get _userInitial => _userName.isNotEmpty
    ? _userName[0].toUpperCase()
    : '?';

// Mock income for net calculation — will come from Supabase
const _mockMonthlyIncome = 85000.0;

// ─── Helpers ──────────────────────────────────────────────────────────────────

/// Indian number format: 1,24,800
String fmtAmount(double v) {
  final s = v.toInt().toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  final rest  = s.substring(0, s.length - 3);
  final groups = <String>[];
  for (var i = rest.length; i > 0; i -= 2) {
    groups.insert(0, rest.substring(i < 2 ? 0 : i - 2, i));
  }
  return '₹${groups.join(',')},$last3';
}

/// Space Grotesk for clean tabular financial figures.
/// Font sizes must come from SageDimens — never pass raw numbers.
TextStyle numStyle(double size, FontWeight weight, Color color) =>
    GoogleFonts.spaceGrotesk(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: size > 28 ? -1.5 : -0.3,
      color: color,
    );

/// Progress bar colour: green below 50%, amber 50–80%, red above 80%.
Color _progressColor(double pct, Color primary) {
  if (pct < 0.5) return primary;                   // sage green — healthy
  if (pct < 0.8) return const Color(0xFFD97706);   // amber — moderate
  return SageColors.error;                          // red — over limit soon
}

// ─── Screen ───────────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int  _monthOffset = 0;
  bool _isLoading   = true;
  bool _hasData     = true; // set false when Supabase returns empty result set

  static const _months = [
    'Jan','Feb','Mar','Apr','May','Jun',
    'Jul','Aug','Sep','Oct','Nov','Dec',
  ];

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  /// Simulates a network fetch. Replace body with real Supabase calls.
  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    // TODO: replace with real Supabase fetch, e.g.:
    //   final rows = await supabase.from('transactions').select(...);
    //   setState(() { _hasData = rows.isNotEmpty; _isLoading = false; });
    // Keeping a short delay so the skeleton is visible during pull-to-refresh.
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    setState(() => _isLoading = false);
    // When wired to Supabase:
    //   final rows = await supabase.from('transactions').select(...);
    //   setState(() { _hasData = rows.isNotEmpty; _isLoading = false; });
  }

  // ── Computed values ────────────────────────────────────────────────────────

  DateTime get _selectedMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month + _monthOffset);
  }

  String get _monthLabel {
    final m = _selectedMonth;
    return '${_months[m.month - 1]} ${m.year}';
  }

  String get _prevMonthLabel =>
      _months[DateTime(_selectedMonth.year, _selectedMonth.month - 1).month - 1];

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 4)  return 'Up late';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  double get _totalSpend =>
      _ccAccounts.fold(0.0, (s, c) => s + c.spent) +
      _savingsAccounts.fold(0.0, (s, a) => a.spent);

  double get _netThisMonth => _mockMonthlyIncome - _totalSpend;

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark  = Theme.of(context).brightness == Brightness.dark;
    final colors  = _PageColors.of(isDark);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: colors.primary,
        backgroundColor: colors.surface,
        onRefresh: _loadData,
        child: _isLoading
            ? _LoadingView(colors: colors)
            : !_hasData
                ? _EmptyView(colors: colors)
                : _ContentView(
                    colors:         colors,
                    monthOffset:    _monthOffset,
                    monthLabel:     _monthLabel,
                    prevMonthLabel: _prevMonthLabel,
                    greeting:       _greeting,
                    totalSpend:     _totalSpend,
                    netThisMonth:   _netThisMonth,
                    onPrev:         () => setState(() => _monthOffset--),
                    onNext:         _monthOffset < 0
                        ? () => setState(() => _monthOffset++)
                        : null,
                    onPickMonth:    _showMonthPicker,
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
              top: Radius.circular(SageDimens.radiusXL))),
      builder: (ctx) {
        final c = _PageColors.of(Theme.of(ctx).brightness == Brightness.dark);
        return Container(
          color: c.surface,
          padding: const EdgeInsets.fromLTRB(
              SageDimens.xl, SageDimens.md, SageDimens.xl, SageDimens.section),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40, height: 4,
                  decoration: BoxDecoration(
                      color: c.border,
                      borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: SageDimens.lg),
              Text('Select Month',
                  style: TextStyle(fontSize: 16,
                      fontWeight: FontWeight.w600, color: c.textPrimary)),
              const SizedBox(height: SageDimens.md),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4, childAspectRatio: 2.2,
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
                      setState(() => _monthOffset = offset);
                      Navigator.pop(ctx);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel ? c.primary.withOpacity(0.15) : Colors.transparent,
                        borderRadius: BorderRadius.circular(SageDimens.radiusSM),
                        border: Border.all(color: sel ? c.primary : c.border),
                      ),
                      child: Text(label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                            color: sel ? c.primary : c.textPrimary.withOpacity(0.7),
                          )),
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
          SageDimens.lg, SageDimens.md, SageDimens.lg, SageDimens.section),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        // Top bar skeleton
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
        // Summary card skeleton
        _Skeleton(width: double.infinity, height: 110,
            radius: SageDimens.radiusXL, colors: colors),
        const SizedBox(height: SageDimens.xxl),
        // Section label
        _Skeleton(width: 80, height: 12, colors: colors),
        const SizedBox(height: SageDimens.sm),
        // Account card skeleton
        _Skeleton(width: double.infinity, height: SageDimens.accountCardHeight,
            radius: SageDimens.radiusXL, colors: colors),
        const SizedBox(height: SageDimens.xxl),
        // Transactions skeleton
        _Skeleton(width: 80, height: 12, colors: colors),
        const SizedBox(height: SageDimens.sm),
        _Skeleton(width: double.infinity, height: 220,
            radius: SageDimens.radiusXL, colors: colors),
      ],
    );
  }
}

/// A pulsing grey placeholder block — no extra package needed.
class _Skeleton extends StatefulWidget {
  const _Skeleton({
    required this.width, required this.height,
    required this.colors, this.radius = 8,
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
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _anim = Tween(begin: 0.4, end: 0.9).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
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
          color: widget.colors.border.withOpacity(_anim.value),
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
              width: 72, height: 72,
              decoration: BoxDecoration(
                color: colors.primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(SageDimens.radiusXL),
              ),
              child: Icon(Icons.upload_file_outlined,
                  size: 32, color: colors.primary),
            ),
            const SizedBox(height: SageDimens.lg),
            Text('No data yet',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            const SizedBox(height: SageDimens.xs),
            Text(
              'Import your first bank statement\nusing the CLI to get started.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14, height: 1.5, color: colors.textMuted),
            ),
            const SizedBox(height: SageDimens.xl),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: SageDimens.lg, vertical: SageDimens.sm),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(SageDimens.radiusSM),
              ),
              child: Text('How to import',
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Content view (the real screen) ──────────────────────────────────────────

class _ContentView extends StatelessWidget {
  const _ContentView({
    required this.colors,
    required this.monthOffset,
    required this.monthLabel,
    required this.prevMonthLabel,
    required this.greeting,
    required this.totalSpend,
    required this.netThisMonth,
    required this.onPrev,
    required this.onPickMonth,
    this.onNext,
  });

  final _PageColors colors;
  final int monthOffset;
  final String monthLabel, prevMonthLabel, greeting;
  final double totalSpend, netThisMonth;
  final VoidCallback onPrev, onPickMonth;
  final VoidCallback? onNext;

  // Mock delta — will come from comparing current vs previous month in Supabase
  static const _spendDelta = 12.0;
  static const _spendUp    = true;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: SageDimens.section),
      children: [

        // ── Top bar ────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(
              SageDimens.lg, SageDimens.md, SageDimens.lg, 0),
          child: Row(
            children: [
              Text('sage',
                  style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w800,
                    letterSpacing: -0.5, color: colors.primary,
                  )),
              const Spacer(),
              IconButton(
                icon: Icon(Icons.notifications_outlined,
                    color: colors.textSecondary, size: 22),
                onPressed: () {},
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: SageDimens.xs),
              CircleAvatar(
                radius: SageDimens.avatarRadius,
                backgroundColor: colors.primary.withOpacity(0.15),
                child: Text(_userInitial,
                    style: TextStyle(fontSize: 14,
                        fontWeight: FontWeight.w700, color: colors.primary)),
              ),
            ],
          ),
        ),

        // ── Greeting ───────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(
              SageDimens.lg, SageDimens.md, SageDimens.lg, 0),
          child: Text('$greeting, $_userName',
              style: TextStyle(fontSize: 13,
                  fontWeight: FontWeight.w500, color: colors.textMuted)),
        ),

        const SizedBox(height: SageDimens.sm),

        // ── Summary card ───────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: _SummaryCard(
            colors:         colors,
            totalSpend:     totalSpend,
            netThisMonth:   netThisMonth,
            spendDelta:     _spendDelta,
            spendUp:        _spendUp,
            prevMonthLabel: prevMonthLabel,
            monthLabel:     monthLabel,
            monthOffset:    monthOffset,
            canGoNext:      onNext != null,
            onPrev:         onPrev,
            onNext:         onNext ?? () {},
            onPickMonth:    onPickMonth,
          ),
        ),

        const SizedBox(height: SageDimens.xxl),

        // ── Account slider ─────────────────────────────────────────────────
        _AccountSlider(colors: colors),

        const SizedBox(height: SageDimens.xxl),

        // ── Bills alert ────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: _BillAlertBanner(isDark:
              colors.surface == SageColors.darkSurface),
        ),

        const SizedBox(height: SageDimens.xxl),

        // ── Recent ─────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('RECENT',
                  style: TextStyle(fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.0, color: colors.textMuted)),
              GestureDetector(
                onTap: () {},   // TODO: switch to Transactions tab
                child: Text('See all',
                    style: TextStyle(fontSize: 13,
                        fontWeight: FontWeight.w600, color: colors.primary)),
              ),
            ],
          ),
        ),
        const SizedBox(height: SageDimens.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: _RecentTransactions(colors: colors),
        ),

      ],
    );
  }
}

// ─── Theme color bundle ───────────────────────────────────────────────────────

class _PageColors {
  const _PageColors({
    required this.surface, required this.surfaceLow, required this.border,
    required this.primary, required this.textPrimary,
    required this.textSecondary, required this.textMuted,
  });
  final Color surface, surfaceLow, border, primary;
  final Color textPrimary, textSecondary, textMuted;

  factory _PageColors.of(bool isDark) => isDark
      ? const _PageColors(
          surface:       SageColors.darkSurface,
          surfaceLow:    SageColors.darkSurfaceLow,
          border:        SageColors.darkBorder,
          primary:       SageColors.darkPrimary,
          textPrimary:   SageColors.darkTextPrimary,
          textSecondary: SageColors.darkTextSecondary,
          textMuted:     SageColors.darkTextMuted,
        )
      : const _PageColors(
          surface:       SageColors.surface,
          surfaceLow:    SageColors.surfaceLow,
          border:        SageColors.border,
          primary:       SageColors.primary,
          textPrimary:   SageColors.textPrimary,
          textSecondary: SageColors.textSecondary,
          textMuted:     SageColors.textMuted,
        );
}

// ─── Summary card ─────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.colors, required this.totalSpend, required this.netThisMonth,
    required this.spendDelta, required this.spendUp, required this.prevMonthLabel,
    required this.monthLabel, required this.monthOffset, required this.canGoNext,
    required this.onPrev, required this.onNext, required this.onPickMonth,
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
    final deltaIcon  = spendUp
        ? Icons.arrow_upward_rounded
        : Icons.arrow_downward_rounded;
    final netPositive = netThisMonth >= 0;
    final netColor    = netPositive ? colors.primary : SageColors.error;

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

          // Left — spends + net
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total Spends',
                    style: TextStyle(fontSize: 12,
                        fontWeight: FontWeight.w500, color: colors.textMuted)),
                const SizedBox(height: 4),
                // AnimatedSwitcher triggers on month change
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
                    child: Text(fmtAmount(totalSpend),
                        style: numStyle(SageLayout.heroFontSize(context),
                            FontWeight.w700, colors.textPrimary)),
                  ),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(deltaIcon, size: 13, color: deltaColor),
                  const SizedBox(width: 3),
                  Text('${spendDelta.toStringAsFixed(0)}% vs $prevMonthLabel',
                      style: TextStyle(fontSize: 12,
                          fontWeight: FontWeight.w500, color: deltaColor)),
                ]),
                const SizedBox(height: 10),
                Divider(color: colors.border, thickness: 1, height: 1),
                const SizedBox(height: 10),
                // Net this month
                Row(children: [
                  Text('Net  ',
                      style: TextStyle(fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted)),
                  Text(
                    '${netPositive ? '+' : ''}${fmtAmount(netThisMonth)}',
                    style: numStyle(14, FontWeight.w700, netColor),
                  ),
                ]),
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
                      horizontal: SageDimens.sm, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.primary.withOpacity(0.1),
                    borderRadius:
                        BorderRadius.circular(SageDimens.radiusSM + 2),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(monthLabel,
                        style: TextStyle(fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.primary)),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more_rounded,
                        size: 16, color: colors.primary),
                  ]),
                ),
              ),
              const SizedBox(height: SageDimens.sm - 2),
              Row(children: [
                _ArrowButton(
                    icon: Icons.chevron_left_rounded,
                    color: colors.textMuted,
                    surfaceLow: colors.surfaceLow,
                    onTap: onPrev),
                const SizedBox(width: SageDimens.xs),
                _ArrowButton(
                    icon: Icons.chevron_right_rounded,
                    color: canGoNext
                        ? colors.textMuted
                        : colors.textMuted.withOpacity(0.25),
                    surfaceLow: colors.surfaceLow,
                    onTap: canGoNext ? onNext : null),
              ]),
            ],
          ),

        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon, required this.color,
    required this.surfaceLow, required this.onTap,
  });
  final IconData icon;
  final Color color, surfaceLow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32, height: 32,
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
  const _AccountSlider({required this.colors});
  final _PageColors colors;

  @override
  State<_AccountSlider> createState() => _AccountSliderState();
}

class _AccountSliderState extends State<_AccountSlider> {
  late final PageController _ctrl;
  int _page = 0;
  static const _count = 2;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(
        viewportFraction: SageDimens.cardViewportFraction);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('ACCOUNTS',
                  style: TextStyle(fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.0,
                      color: widget.colors.textMuted)),
              Row(
                children: List.generate(_count, (i) {
                  final active = i == _page;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(left: 4),
                    width: active ? 16 : 6, height: 6,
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
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SageDimens.xs),
                child: _ConsolidatedCCCard(colors: widget.colors),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SageDimens.xs),
                child: _ConsolidatedSavingsCard(colors: widget.colors),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Consolidated CC card ─────────────────────────────────────────────────────

class _ConsolidatedCCCard extends StatelessWidget {
  const _ConsolidatedCCCard({required this.colors});
  final _PageColors colors;

  @override
  Widget build(BuildContext context) {
    final totalSpent = _ccAccounts.fold(0.0, (s, c) => s + c.spent);
    final totalLimit = _ccAccounts.fold(0.0, (s, c) => s + c.limit);
    final pct        = (totalSpent / totalLimit).clamp(0.0, 1.0);
    final barColor   = _progressColor(pct, colors.primary);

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
                Text('Credit',
                    style: TextStyle(fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5, color: colors.textMuted)),
                _Pill(label: '${_ccAccounts.length} cards',
                    color: colors.primary),
              ],
            ),
            const SizedBox(height: SageDimens.xs),
            Text(fmtAmount(totalSpent),
                style: numStyle(SageDimens.fontCardAmount,
                    FontWeight.w700, colors.textPrimary)),
            Text('spent', style: TextStyle(fontSize: 11, color: colors.textMuted)),
            const Spacer(),
            ClipRRect(
              borderRadius: BorderRadius.circular(SageDimens.progressBarHeight),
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
                Text('of ${fmtAmount(totalLimit)}',
                    style: TextStyle(fontSize: 10, color: colors.textMuted)),
                Text('${(pct * 100).toStringAsFixed(0)}% used',
                    style: TextStyle(fontSize: 10,
                        fontWeight: FontWeight.w600, color: barColor)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Consolidated savings card ────────────────────────────────────────────────

class _ConsolidatedSavingsCard extends StatefulWidget {
  const _ConsolidatedSavingsCard({required this.colors});
  final _PageColors colors;

  @override
  State<_ConsolidatedSavingsCard> createState() =>
      _ConsolidatedSavingsCardState();
}

class _ConsolidatedSavingsCardState
    extends State<_ConsolidatedSavingsCard> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final c          = widget.colors;
    final totalBal   = _savingsAccounts.fold(0.0, (s, a) => s + a.balance);
    final totalSpent = _savingsAccounts.fold(0.0, (s, a) => s + a.spent);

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
                Text('Savings',
                    style: TextStyle(fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5, color: c.textMuted)),
                _Pill(label: '${_savingsAccounts.length} acct',
                    color: c.primary),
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
                          SageDimens.fontCardAmount, FontWeight.w700,
                          _revealed
                              ? c.textPrimary
                              : c.textPrimary.withOpacity(0.3),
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
                      color: c.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(SageDimens.radiusSM),
                    ),
                    child: Icon(
                      _revealed
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 16, color: c.primary,
                    ),
                  ),
                ),
              ],
            ),
            Text('balance',
                style: TextStyle(fontSize: 11, color: c.textMuted)),
            const Spacer(),
            Text('${fmtAmount(totalSpent)} spent',
                style: TextStyle(fontSize: 10, color: c.textMuted)),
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
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(SageDimens.radiusSM),
      ),
      child: Text(label,
          style: TextStyle(fontSize: 10,
              fontWeight: FontWeight.w600, color: color)),
    );
  }
}

// ─── Bill alert ───────────────────────────────────────────────────────────────

class _BillAlertBanner extends StatelessWidget {
  const _BillAlertBanner({required this.isDark});
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg  = isDark ? const Color(0xFF2A2218) : const Color(0xFFFFF8EE);
    final bdr = isDark ? const Color(0xFF4A3A20) : const Color(0xFFF5E0B8);
    final fg  = isDark ? const Color(0xFFE8C87A) : const Color(0xFF7A4900);

    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: SageDimens.md, vertical: SageDimens.sm),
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
                children: const [
                  TextSpan(text: 'HDFC bill due in 7 days. ',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: '₹18,240 outstanding.'),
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
  const _RecentTransactions({required this.colors});
  final _PageColors colors;

  static const _txns = [
    _Txn('Swiggy',  'Food',      '−₹480',    '26 Jun', Icons.fastfood_outlined),
    _Txn('Amazon',  'Shopping',  '−₹1,299',  '25 Jun', Icons.shopping_bag_outlined),
    _Txn('Salary',  'Income',    '+₹85,000', '24 Jun', Icons.arrow_downward_rounded),
    _Txn('Uber',    'Transport', '−₹215',    '23 Jun', Icons.directions_car_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SageDimens.radiusXL),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: List.generate(_txns.length, (i) {
          final t          = _txns[i];
          final isIncome   = t.amount.startsWith('+');
          final amountColor = isIncome ? colors.primary : colors.textPrimary;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: SageDimens.md,
                    vertical: SageDimens.sm + 2),
                child: Row(
                  children: [
                    Container(
                      width: SageDimens.iconBoxSize,
                      height: SageDimens.iconBoxSize,
                      decoration: BoxDecoration(
                        color: colors.surfaceLow,
                        borderRadius:
                            BorderRadius.circular(SageDimens.iconBoxRadius),
                      ),
                      child: Icon(t.icon, size: 18,
                          color: colors.textSecondary),
                    ),
                    const SizedBox(width: SageDimens.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.name,
                              style: TextStyle(fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: colors.textPrimary)),
                          const SizedBox(height: 2),
                          Text(t.category,
                              style: TextStyle(
                                  fontSize: 12, color: colors.textMuted)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(t.amount,
                            style: numStyle(SageDimens.fontListAmount,
                                FontWeight.w600, amountColor)),
                        const SizedBox(height: 2),
                        Text(t.date,
                            style: TextStyle(
                                fontSize: 11, color: colors.textMuted)),
                      ],
                    ),
                  ],
                ),
              ),
              if (i < _txns.length - 1)
                Divider(
                    color: colors.border, thickness: 1, height: 1,
                    indent: SageDimens.md + SageDimens.iconBoxSize +
                        SageDimens.sm),
            ],
          );
        }),
      ),
    );
  }
}

class _Txn {
  const _Txn(this.name, this.category, this.amount, this.date, this.icon);
  final String name, category, amount, date;
  final IconData icon;
}
