import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/answer_choice.dart';
import 'models/account_user.dart';
import 'models/app_settings.dart';
import 'models/practice_draft.dart';
import 'models/practice_record.dart';
import 'models/progress_store.dart';
import 'models/question_bank.dart';
import 'models/question_comment.dart';
import 'models/question_translation.dart';
import 'models/translation_language.dart';
import 'repositories/account_repository.dart';
import 'repositories/progress_repository.dart';
import 'repositories/question_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/translation_repository.dart';

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return const AccountRepository();
});

final accountUserProvider = StreamProvider<AccountUser?>((ref) {
  return ref.watch(accountRepositoryProvider).authStateChanges();
});

final questionRepositoryProvider = Provider<QuestionRepository>((ref) {
  return const QuestionRepository();
});

/// The banks that hold the questions of a [QuestionBankQuery]. Each bank is
/// loaded once and shared with [questionBankProvider].
final questionBanksProvider = FutureProvider.autoDispose
    .family<List<QuestionBank>, QuestionBankQuery>((ref, query) async {
      final summaries = await ref.watch(questionBankSummariesProvider.future);
      return Future.wait([
        for (final bankId in query.bankIds(summaries))
          ref.watch(questionBankProvider(bankId).future),
      ]);
    });

final questionBankProvider = FutureProvider.family<QuestionBank, String>((
  ref,
  bankId,
) async {
  return ref.watch(questionRepositoryProvider).loadBank(bankId);
});

final questionBankSummariesProvider = FutureProvider<List<QuestionBankSummary>>(
  (ref) async {
    return ref.watch(questionRepositoryProvider).loadBankSummaries();
  },
);

final questionBankSummaryProvider =
    FutureProvider.family<QuestionBankSummary, String>((ref, bankId) async {
      return ref.watch(questionRepositoryProvider).loadBankSummary(bankId);
    });

final progressRepositoryProvider = Provider<ProgressRepository>((ref) {
  return ProgressRepository(
    idTokenProvider: ref.watch(accountRepositoryProvider).getIdToken,
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return const SettingsRepository();
});

final translationRepositoryProvider = Provider<TranslationRepository>((ref) {
  return TranslationRepository();
});

typedef QuestionTranslationLookup = ({
  DriverQuestion question,
  bool generateIfMissing,
  TranslationLanguage language,
});

final questionTranslationProvider = FutureProvider.autoDispose
    .family<QuestionTranslation?, QuestionTranslationLookup>((ref, lookup) {
      final question = lookup.question;
      final local = QuestionTranslation(
        question: lookup.language == TranslationLanguage.chinese
            ? question.questionChinese
            : null,
        explanation: lookup.language == TranslationLanguage.chinese
            ? question.explanationChinese
            : null,
        subquestions: [
          for (final subquestion in question.subquestions)
            lookup.language == TranslationLanguage.chinese
                ? subquestion.textChinese
                : null,
        ],
      );
      if (local.isComplete(
        hasExplanation: question.explanation.isNotEmpty,
        subquestionCount: question.subquestions.length,
      )) {
        return Future.value(local);
      }

      return ref
          .watch(translationRepositoryProvider)
          .getQuestionTranslation(
            question,
            language: lookup.language,
            generateIfMissing: lookup.generateIfMissing,
          )
          .then((remote) => local.merge(remote));
    });

final settingsControllerProvider =
    AsyncNotifierProvider<SettingsController, AppSettings>(
      SettingsController.new,
    );

final progressControllerProvider =
    AsyncNotifierProvider<ProgressController, ProgressStore>(
      ProgressController.new,
      // Keeps trying, so that the progress appears when the connection is back.
      retry: (retryCount, error) =>
          Duration(seconds: math.min(30, 1 << math.min(retryCount, 5))),
    );

class SettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() {
    return ref.watch(settingsRepositoryProvider).load();
  }

  Future<void> _saveSettings(AppSettings settings) async {
    state = AsyncData(settings);
    await ref.watch(settingsRepositoryProvider).save(settings);
  }

  Future<void> setDarkMode(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(darkMode: value));
  }

  Future<void> setAutoAdvance(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(autoAdvance: value));
  }

  Future<void> setShowRuby(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(showRuby: value));
  }

  Future<void> setShowChinese(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(showChinese: value));
  }

  Future<void> setShowEnglish(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(showEnglish: value));
  }

  Future<void> setShowVietnamese(bool value) async {
    final current = state.value ?? AppSettings.defaults();
    await _saveSettings(current.copyWith(showVietnamese: value));
  }
}

class ProgressController extends AsyncNotifier<ProgressStore> {
  static const _uploadDebounce = Duration(milliseconds: 900);

  String? _userId;
  Timer? _uploadTimer;
  Future<void> _lastUpload = Future<void>.value();
  int _failedUploads = 0;

  /// The store that the server has, so that it is not uploaded again.
  ProgressStore? _uploadedStore;

  @override
  Future<ProgressStore> build() async {
    // Belongs to this build only. It unmounts when another user signs in.
    final ref = this.ref;
    final repository = ref.watch(progressRepositoryProvider);
    _userId = null;
    _uploadedStore = null;
    _failedUploads = 0;
    // The browser may discard a hidden page, so do not wait for the timer.
    final lifecycle = AppLifecycleListener(
      onHide: () => unawaited(uploadPendingChanges().catchError((_) {})),
    );
    ref.onDispose(() {
      _uploadTimer?.cancel();
      lifecycle.dispose();
    });
    // Until the sign-in state is known this keeps loading, because an empty
    // store would look like a user without any progress.
    final userId = await ref.watch(
      accountUserProvider.selectAsync((user) => user?.id),
    );
    if (userId == null) {
      return ProgressStore.empty();
    }
    final store = await repository.load(userId);
    if (ref.mounted) {
      _userId = userId;
      _uploadedStore = store;
    }
    return store;
  }

  /// Applies [change] to the progress and uploads the result.
  ///
  /// Every upload replaces the whole document on the server. A change must
  /// therefore wait until the progress has loaded, or the upload would delete
  /// everything that was not loaded yet.
  ///
  /// If the upload fails, the change stays in the app and is uploaded again
  /// later. With [inBackground] this returns without waiting for the upload,
  /// and changes in quick succession are uploaded once.
  Future<void> _update(
    ProgressStore Function(ProgressStore store) change, {
    bool inBackground = false,
  }) async {
    if (!ref.mounted) {
      return;
    }
    if (state.isLoading || state.hasError) {
      final userId = ref.read(accountUserProvider).value?.id;
      await future;
      if (!ref.mounted || userId != _userId) {
        return;
      }
    }
    if (_userId == null) {
      return;
    }
    state = AsyncData(change(state.requireValue));
    _failedUploads = 0;
    if (inBackground) {
      _scheduleUpload(_uploadDebounce);
      return;
    }
    await _upload();
  }

  void _scheduleUpload(Duration delay) {
    _uploadTimer?.cancel();
    _uploadTimer = Timer(delay, () => unawaited(_upload().catchError((_) {})));
  }

  /// Uploads the newest progress after the uploads that already run.
  Future<void> _upload() {
    _uploadTimer?.cancel();
    final userId = _userId;
    return _lastUpload = _lastUpload.catchError((_) {}).then((_) async {
      if (!ref.mounted || userId == null || userId != _userId) {
        return;
      }
      final store = state.requireValue;
      if (identical(store, _uploadedStore)) {
        return;
      }
      try {
        await ref.read(progressRepositoryProvider).save(userId, store);
        if (userId == _userId) {
          _uploadedStore = store;
          _failedUploads = 0;
        }
      } catch (_) {
        if (ref.mounted && userId == _userId) {
          _failedUploads += 1;
          _scheduleUpload(Duration(seconds: 2 << math.min(_failedUploads, 6)));
        }
        rethrow;
      }
    });
  }

  /// Uploads the changes that the server does not have yet.
  Future<void> uploadPendingChanges() => _upload();

  Future<void> recordAnswer({
    required String questionId,
    required AnswerChoice? selectedAnswer,
    required AnswerChoice correctAnswer,
    bool? isCorrectOverride,
  }) {
    return _update(
      (store) => store.recordAnswer(
        questionId: questionId,
        selectedAnswer: selectedAnswer,
        correctAnswer: correctAnswer,
        isCorrectOverride: isCorrectOverride,
      ),
      inBackground: true,
    );
  }

  /// Saves the [record] of a finished session with its [answers] and removes
  /// the session's draft. A second call for the same record only makes sure
  /// that it is uploaded.
  Future<void> completeSession(
    PracticeRecord record, {
    List<
          ({
            String questionId,
            AnswerChoice? selectedAnswer,
            AnswerChoice correctAnswer,
            bool isCorrect,
          })
        >
        answers =
        const [],
  }) {
    return _update((store) {
      if (store.records.any((saved) => saved.id == record.id)) {
        return store;
      }
      var next = store;
      for (final answer in answers) {
        next = next.recordAnswer(
          questionId: answer.questionId,
          selectedAnswer: answer.selectedAnswer,
          correctAnswer: answer.correctAnswer,
          isCorrectOverride: answer.isCorrect,
        );
      }
      return next.addRecord(record).removeDraft(record.sessionId);
    });
  }

  Future<void> saveDraft(PracticeDraft draft, {bool inBackground = false}) {
    return _update(
      (store) => store.saveDraft(draft),
      inBackground: inBackground,
    );
  }

  Future<void> removeDraft(String sessionId) {
    return _update((store) => store.removeDraft(sessionId), inBackground: true);
  }

  Future<void> setFavorite({
    required String stageId,
    required String questionId,
    required bool isFavorite,
  }) {
    return _update((store) {
      final isStored = store.isFavorite(
        stageId: stageId,
        questionId: questionId,
      );
      return isStored == isFavorite
          ? store
          : store.toggleFavorite(stageId: stageId, questionId: questionId);
    }, inBackground: true);
  }

  Future<void> addComment({
    required String questionId,
    required String text,
    required String authorLabel,
    String? authorId,
  }) {
    final createdAt = DateTime.now();
    return _update(
      (store) => store.addComment(
        QuestionComment(
          id: '$questionId|${createdAt.microsecondsSinceEpoch}',
          questionId: questionId,
          text: text,
          authorLabel: authorLabel,
          authorId: authorId ?? _userId,
          createdAt: createdAt,
        ),
      ),
      inBackground: true,
    );
  }

  Future<void> removeComment({
    required String questionId,
    required String commentId,
  }) {
    return _update(
      (store) =>
          store.removeComment(questionId: questionId, commentId: commentId),
      inBackground: true,
    );
  }
}
