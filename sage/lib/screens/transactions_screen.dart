import 'package:flutter/material.dart';
import '../theme.dart';

class TransactionsScreen extends StatelessWidget {
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark   = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? SageColors.darkTextPrimary : SageColors.textPrimary;
    final textMuted   = isDark ? SageColors.darkTextMuted   : SageColors.textMuted;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text('Transactions',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: textPrimary,
                )),
          ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.receipt_long_outlined, size: 48, color: textMuted),
                  const SizedBox(height: 16),
                  Text('Coming soon',
                      style: TextStyle(fontSize: 16,
                          fontWeight: FontWeight.w500, color: textMuted)),
                  const SizedBox(height: 8),
                  Text(
                    'Filter by category, date range, or card.\nAI-tagged with manual override.',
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
