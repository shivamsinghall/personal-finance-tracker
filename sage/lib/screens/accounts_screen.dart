import 'package:flutter/material.dart';
import '../theme.dart';

// Plain widget — no Scaffold. AppShell (main.dart) is the single Scaffold.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary  = isDark ? SageColors.darkTextPrimary  : SageColors.textPrimary;
    final textMuted    = isDark ? SageColors.darkTextMuted    : SageColors.textMuted;
    final primary      = isDark ? SageColors.darkPrimary      : SageColors.primary;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text('Accounts',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: textPrimary,
                )),
          ),
          // Placeholder body
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.account_balance_wallet_outlined,
                      size: 48, color: textMuted),
                  const SizedBox(height: 16),
                  Text('Coming soon',
                      style: TextStyle(fontSize: 16,
                          fontWeight: FontWeight.w500, color: textMuted)),
                  const SizedBox(height: 8),
                  Text(
                    'Per-card breakdown with spend\nanalysis and statement history.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13,
                        color: textMuted.withValues(alpha: 0.7)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
