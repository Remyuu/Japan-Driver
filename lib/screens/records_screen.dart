import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/liquid_glass.dart';
import '../models/answer_choice.dart';
import '../models/app_settings.dart';
import '../models/practice_record.dart';
import '../models/question_bank.dart';
import '../models/question_translation.dart';
import '../models/translation_language.dart';
import '../navigation_transitions.dart';
import '../providers.dart';
import '../translation_messages.dart';
import '../widgets/account_gate.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/progress_gate.dart';
import '../widgets/ruby_text.dart';

class RecordsScreen extends ConsumerWidget {
  const RecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(accountUserProvider);
    final user = userAsync.value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('解答記録'),
        leading: IconButton(
          tooltip: '戻る',
          onPressed: () => context.popOrGoBack('/'),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        actions: const [AppSettingsButton(), SizedBox(width: 4)],
      ),
      body: LiquidBackground(
        child: userAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : user == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: AccountRequiredCard(
                      title: '解答記録にはアカウント連携が必要です',
                      message: '試験形式の解答カードは連携したアカウントに保存されます。',
                      icon: Icons.fact_check_outlined,
                    ),
                  ),
                ),
              )
            : ProgressGate(
                builder: (context, progress) => ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 840),
                        child: progress.records.isEmpty
                            ? const _EmptyRecords()
                            : Column(
                                children: [
                                  for (final record in progress.records) ...[
                                    _RecordCard(record: record),
                                    const SizedBox(height: 12),
                                  ],
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class RecordDetailScreen extends ConsumerStatefulWidget {
  const RecordDetailScreen({super.key, required this.recordId});

  final String recordId;

  @override
  ConsumerState<RecordDetailScreen> createState() => _RecordDetailScreenState();
}

class _RecordDetailScreenState extends ConsumerState<RecordDetailScreen> {
  static const _pageSize = 5;
  final ScrollController _scrollController = ScrollController();
  int _visibleAnswerCount = _pageSize;
  bool _showWrongOnly = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreAnswers);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_loadMoreAnswers)
      ..dispose();
    super.dispose();
  }

  void _loadMoreAnswers() {
    if (!mounted ||
        !_scrollController.hasClients ||
        _scrollController.position.extentAfter > 480) {
      return;
    }
    final progress = ref.read(progressControllerProvider).value;
    final record = progress?.records
        .where((record) => record.id == widget.recordId)
        .firstOrNull;
    final answerCount = _showWrongOnly
        ? record?.wrongCount
        : record?.totalCount;
    if (record == null ||
        answerCount == null ||
        _visibleAnswerCount >= answerCount) {
      return;
    }
    setState(() {
      _visibleAnswerCount = (_visibleAnswerCount + _pageSize).clamp(
        0,
        answerCount,
      );
    });
  }

  void _setShowWrongOnly(bool value) {
    if (_showWrongOnly == value) {
      return;
    }
    setState(() {
      _showWrongOnly = value;
      _visibleAnswerCount = _pageSize;
    });
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(accountUserProvider);
    final user = userAsync.value;
    final progressAsync = ref.watch(progressControllerProvider);
    final record = progressAsync.value?.records
        .where((record) => record.id == widget.recordId)
        .firstOrNull;
    final banksAsync = ref.watch(
      questionBanksProvider(
        QuestionBankQuery(
          questionIds: {
            for (final answer
                in record?.answers ?? const <PracticeRecordAnswer>[])
              answer.questionId,
          },
          preferredBankId: record?.sessionId.split('|').first,
        ),
      ),
    );
    final settings =
        ref.watch(settingsControllerProvider).value ?? AppSettings.defaults();
    if (banksAsync.hasValue) {
      // On a tall screen the first answers may not fill the page, and a page
      // that cannot scroll would never load the next ones.
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMoreAnswers());
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('解答カード'),
        leading: IconButton(
          tooltip: '戻る',
          onPressed: () => context.popOrGoBack('/records'),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        actions: const [AppSettingsButton(), SizedBox(width: 4)],
      ),
      body: LiquidBackground(
        child: userAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : user == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: AccountRequiredCard(
                      title: '解答記録にはアカウント連携が必要です',
                      message: '解答カードを見るには先にアカウントを連携してください。',
                      icon: Icons.fact_check_outlined,
                    ),
                  ),
                ),
              )
            : progressAsync.hasError
            ? ProgressLoadError(error: progressAsync.error!)
            : progressAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : record == null
            ? const Center(child: Text('記録が見つかりません'))
            : ListView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 840),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _RecordSummary(record: record),
                          const SizedBox(height: 12),
                          _SavedAnswerSheet(record: record),
                          const SizedBox(height: 12),
                          banksAsync.when(
                            data: (banks) => _RecordQuestionList(
                              record: record,
                              banks: banks,
                              visibleCount: _visibleAnswerCount,
                              showWrongOnly: _showWrongOnly,
                              onShowWrongOnlyChanged: _setShowWrongOnly,
                              showRuby: settings.showRuby,
                              translationLanguages:
                                  settings.enabledTranslationLanguages,
                            ),
                            loading: () => const LiquidGlass(
                              padding: EdgeInsets.all(20),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                            error: (error, stackTrace) => LiquidGlass(
                              padding: const EdgeInsets.all(20),
                              child: Text('$error'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record});

  final PracticeRecord record;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      onTap: () =>
          context.pushOnce('/records/${Uri.encodeComponent(record.id)}'),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const LiquidIconBadge(
            icon: Icons.fact_check_outlined,
            color: LiquidColors.sky,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.subtitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _formatDate(record.completedAt),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: LiquidColors.muted(context),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _SmallPill(label: record.mode == 'exam' ? '試験形式' : '練習'),
                    _SmallPill(
                      label: record.mode == 'exam'
                          ? '${record.scorePoints} / ${record.totalPoints}'
                          : '${record.correctCount} / ${record.totalCount}',
                    ),
                    _SmallPill(label: '間違い ${record.wrongCount}'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _RecordSummary extends StatelessWidget {
  const _RecordSummary({required this.record});

  final PracticeRecord record;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      padding: const EdgeInsets.all(16),
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const LiquidIconBadge(
                icon: Icons.receipt_long_outlined,
                color: LiquidColors.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  record.subtitle,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _formatDate(record.completedAt),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: LiquidColors.muted(context)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SmallPill(label: record.mode == 'exam' ? '試験形式' : '練習'),
              _SmallPill(
                label: record.mode == 'exam'
                    ? '得点 ${record.scorePoints} / ${record.totalPoints}'
                    : '正解 ${record.correctCount}',
              ),
              _SmallPill(label: '不正解 ${record.wrongCount}'),
              _SmallPill(label: '全${record.totalCount}問'),
            ],
          ),
        ],
      ),
    );
  }
}

class _SavedAnswerSheet extends StatelessWidget {
  const _SavedAnswerSheet({required this.record});

  final PracticeRecord record;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '解答カード',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                record.mode == 'exam'
                    ? '${record.scorePoints} / ${record.totalPoints}'
                    : '${record.correctCount} / ${record.totalCount}',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < record.answers.length; i += 1)
                _SavedAnswerCell(number: i + 1, answer: record.answers[i]),
            ],
          ),
        ],
      ),
    );
  }
}

class _SavedAnswerCell extends StatelessWidget {
  const _SavedAnswerCell({required this.number, required this.answer});

  final int number;
  final PracticeRecordAnswer answer;

  @override
  Widget build(BuildContext context) {
    final isCorrect = answer.isCorrect;
    final color = isCorrect ? LiquidColors.success : LiquidColors.danger;
    final background = color.withValues(
      alpha: LiquidColors.isDark(context) ? 0.20 : 0.12,
    );

    return Tooltip(
      message:
          '問$number あなた：${_answerChoiceLabels(answer.selectedAnswers)} / 答え：${_answerChoiceLabels(answer.correctAnswers)}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: color, width: 1.2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: Text(
              '$number',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecordQuestionList extends StatelessWidget {
  const _RecordQuestionList({
    required this.record,
    required this.banks,
    required this.visibleCount,
    required this.showWrongOnly,
    required this.onShowWrongOnlyChanged,
    required this.showRuby,
    required this.translationLanguages,
  });

  final PracticeRecord record;
  final List<QuestionBank> banks;
  final int visibleCount;
  final bool showWrongOnly;
  final ValueChanged<bool> onShowWrongOnlyChanged;
  final bool showRuby;
  final List<TranslationLanguage> translationLanguages;

  @override
  Widget build(BuildContext context) {
    final questionsById = _questionsByCanonicalId(record, banks);
    final answers = [
      for (var i = 0; i < record.answers.length; i += 1)
        if (!showWrongOnly || !record.answers[i].isCorrect)
          (index: i, answer: record.answers[i]),
    ];
    final visibleAnswers = answers.take(visibleCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                showWrongOnly ? '間違えた問題' : '解答した問題',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('只看错题')),
                ButtonSegment(value: false, label: Text('全部')),
              ],
              selected: {showWrongOnly},
              onSelectionChanged: (values) {
                onShowWrongOnlyChanged(values.single);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (answers.isEmpty)
          LiquidGlass(
            padding: const EdgeInsets.all(20),
            child: Text(showWrongOnly ? '間違えた問題はありません' : '保存された解答はありません'),
          ),
        for (final entry in visibleAnswers) ...[
          _RecordQuestionCard(
            number: entry.index + 1,
            answer: entry.answer,
            question: questionsById[entry.answer.questionId],
            showRuby: showRuby,
            translationLanguages: translationLanguages,
          ),
          const SizedBox(height: 12),
        ],
        // Scrolling here adds the next answers at once. A progress indicator
        // would repaint the page all the time, also while it is off screen.
        if (visibleAnswers.length < answers.length) const SizedBox(height: 60),
      ],
    );
  }

  Map<String, DriverQuestion> _questionsByCanonicalId(
    PracticeRecord record,
    List<QuestionBank> banks,
  ) {
    final preferredBankId = record.sessionId.split('|').first;
    final orderedBanks = [
      for (final bank in banks)
        if (bank.id == preferredBankId) bank,
      for (final bank in banks)
        if (bank.id != preferredBankId) bank,
    ];
    final result = <String, DriverQuestion>{};
    for (final bank in orderedBanks) {
      for (final question in bank.questions) {
        result.putIfAbsent(question.canonicalId, () => question);
      }
    }
    return result;
  }
}

class _RecordQuestionCard extends ConsumerWidget {
  const _RecordQuestionCard({
    required this.number,
    required this.answer,
    required this.question,
    required this.showRuby,
    required this.translationLanguages,
  });

  final int number;
  final PracticeRecordAnswer answer;
  final DriverQuestion? question;
  final bool showRuby;
  final List<TranslationLanguage> translationLanguages;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCorrect = answer.isCorrect;
    final color = isCorrect ? LiquidColors.success : LiquidColors.danger;
    final question = this.question;
    final translations = <TranslationLanguage, _RecordTranslationState>{};
    final retryTranslations = <TranslationLanguage, VoidCallback>{};
    if (question != null) {
      for (final language in translationLanguages) {
        final lookup = (
          question: question,
          language: language,
          generateIfMissing: true,
        );
        final translationAsync = ref.watch(questionTranslationProvider(lookup));
        translations[language] = _RecordTranslationState.fromQuestion(
          question,
          language,
        ).withAsync(translationAsync);
        retryTranslations[language] = () {
          ref.invalidate(questionTranslationProvider(lookup));
        };
      }
    }

    return LiquidGlass(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isCorrect
                    ? Icons.check_circle_outline_rounded
                    : Icons.cancel_outlined,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '問$number',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (question == null)
            Text('問題文を読み込めませんでした（${answer.questionId}）')
          else ...[
            RubyText(
              text: question.questionText,
              rubyHtml: question.questionRubyHtml,
              showRuby: showRuby,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            for (final entry in translations.entries) ...[
              const SizedBox(height: 8),
              _RecordTranslation(
                language: entry.key,
                text: entry.value.value.question,
                isLoading: entry.value.isLoading,
                error: entry.value.error,
                onRetry: retryTranslations[entry.key],
              ),
            ],
            if (question.questionImageAssetPaths.isNotEmpty) ...[
              const SizedBox(height: 12),
              _RecordImageList(paths: question.questionImageAssetPaths),
            ],
            if (question.subquestions.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (var i = 0; i < question.subquestions.length; i += 1) ...[
                RubyText(
                  text: '(${i + 1}) ${question.subquestions[i].text}',
                  rubyHtml: question.subquestions[i].rubyHtml == null
                      ? null
                      : '(${i + 1}) ${question.subquestions[i].rubyHtml}',
                  showRuby: showRuby,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                for (final entry in translations.entries) ...[
                  const SizedBox(height: 8),
                  _RecordTranslation(
                    language: entry.key,
                    text: entry.value.value.subquestionAt(i),
                    isLoading: entry.value.isLoading,
                    error: entry.value.error,
                    onRetry: retryTranslations[entry.key],
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'あなた：${i < answer.selectedAnswers.length ? _answerChoiceLabel(answer.selectedAnswers[i]) : '未回答'} / '
                  '正解：${i < answer.correctAnswers.length ? answer.correctAnswers[i].label : question.subquestions[i].answer.label}',
                ),
                if (i != question.subquestions.length - 1)
                  const Divider(height: 24),
              ],
            ],
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SmallPill(
                label: 'あなたの答え ${_answerChoiceLabels(answer.selectedAnswers)}',
              ),
              _SmallPill(
                label:
                    '正解 ${answer.correctAnswers.map((value) => value.label).join(' / ')}',
              ),
            ],
          ),
          if (question != null && question.explanation.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('解説', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            RubyText(
              text: question.explanation,
              rubyHtml: question.explanationRubyHtml,
              showRuby: showRuby,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            for (final entry in translations.entries) ...[
              const SizedBox(height: 8),
              _RecordTranslation(
                language: entry.key,
                text: entry.value.value.explanation,
                isLoading: entry.value.isLoading,
                error: entry.value.error,
                onRetry: retryTranslations[entry.key],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _RecordTranslationState {
  const _RecordTranslationState({
    required this.value,
    required this.isLoading,
    this.error,
  });

  final QuestionTranslation value;
  final bool isLoading;
  final Object? error;

  factory _RecordTranslationState.fromQuestion(
    DriverQuestion question,
    TranslationLanguage language,
  ) {
    final hasBundledTranslation = language == TranslationLanguage.chinese;
    return _RecordTranslationState(
      value: QuestionTranslation(
        question: hasBundledTranslation ? question.questionChinese : null,
        explanation: hasBundledTranslation ? question.explanationChinese : null,
        subquestions: [
          for (final subquestion in question.subquestions)
            hasBundledTranslation ? subquestion.textChinese : null,
        ],
      ),
      isLoading: false,
    );
  }

  _RecordTranslationState withAsync(
    AsyncValue<QuestionTranslation?> translationAsync,
  ) {
    return _RecordTranslationState(
      value: value.merge(translationAsync.value),
      isLoading: translationAsync.isLoading,
      error: translationAsync.error,
    );
  }
}

class _RecordTranslation extends StatelessWidget {
  const _RecordTranslation({
    required this.language,
    required this.text,
    required this.isLoading,
    required this.error,
    required this.onRetry,
  });

  final TranslationLanguage language;
  final String? text;
  final bool isLoading;
  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final color = switch (language) {
      TranslationLanguage.chinese => LiquidColors.vermilion,
      TranslationLanguage.english => LiquidColors.sky,
      TranslationLanguage.vietnamese => LiquidColors.amber,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(
          alpha: LiquidColors.isDark(context) ? 0.16 : 0.10,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            language.displayLabel,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          if (text != null)
            Text(text!)
          else if (isLoading)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                Text(language.loadingMessage),
              ],
            )
          else ...[
            Text(translationFailureMessage(language, error)),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(language.retryLabel),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _RecordImageList extends StatelessWidget {
  const _RecordImageList({required this.paths});

  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final path in paths) ...[
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: LiquidColors.hairline(context)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Image.asset(
                    path,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(path),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _SmallPill extends StatelessWidget {
  const _SmallPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: LiquidColors.glassFill(context),
        border: Border.all(color: LiquidColors.hairline(context)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(label),
      ),
    );
  }
}

class _EmptyRecords extends StatelessWidget {
  const _EmptyRecords();

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      padding: const EdgeInsets.all(20),
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LiquidIconBadge(
            icon: Icons.fact_check_outlined,
            color: LiquidColors.sky,
          ),
          const SizedBox(height: 12),
          Text(
            'まだ記録がありません',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            '一通り答えると、ここに解答カードが保存されます。',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: LiquidColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDate(DateTime value) {
  final local = value.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}/$month/$day $hour:$minute';
}

String _answerChoiceLabels(Iterable<AnswerChoice?> answers) {
  return answers.map(_answerChoiceLabel).join(' / ');
}

String _answerChoiceLabel(AnswerChoice? answer) {
  return answer?.label ?? '未回答';
}
