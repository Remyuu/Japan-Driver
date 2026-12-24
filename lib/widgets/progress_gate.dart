import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/liquid_glass.dart';
import '../models/progress_store.dart';
import '../providers.dart';

/// Builds a page from the signed-in user's progress once it has loaded.
///
/// An empty store in the meantime would tell users that their records are gone.
class ProgressGate extends ConsumerWidget {
  const ProgressGate({super.key, required this.builder});

  final Widget Function(BuildContext context, ProgressStore progress) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(progressControllerProvider);
    if (progress.hasError) {
      return ProgressLoadError(error: progress.error!);
    }
    if (progress.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return builder(context, progress.requireValue);
  }
}

class ProgressLoadError extends ConsumerWidget {
  const ProgressLoadError({super.key, required this.error, this.onContinue});

  final Object error;

  /// Goes on without the saved progress, for a page that works without it.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: LiquidGlass(
            padding: const EdgeInsets.all(20),
            strong: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '保存データを読み込めませんでした',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text('$error'),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          ref.invalidate(progressControllerProvider),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('再試行'),
                    ),
                    if (onContinue != null)
                      OutlinedButton(
                        onPressed: onContinue,
                        child: const Text('最初から始める'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
