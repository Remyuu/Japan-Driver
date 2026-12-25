import 'dart:math';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:japan_driver/models/answer_choice.dart';
import 'package:japan_driver/models/practice_draft.dart';
import 'package:japan_driver/models/practice_record.dart';
import 'package:japan_driver/models/progress_store.dart';
import 'package:japan_driver/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';
import 'support/page_visibility.dart';

/// The app on one device, without its pages.
class _Device {
  _Device(FakeBackend backend)
    : _container = ProviderContainer(
        overrides: backend.overrides(banks: const []),
      ) {
    _container.listen(progressControllerProvider, (_, _) {});
  }

  final ProviderContainer _container;

  ProgressController get controller =>
      _container.read(progressControllerProvider.notifier);

  ProgressStore get progress =>
      _container.read(progressControllerProvider).requireValue;

  void answer(String questionId, {bool isCorrect = true}) {
    controller.recordAnswer(
      questionId: questionId,
      selectedAnswer: AnswerChoice.circle,
      correctAnswer: isCorrect ? AnswerChoice.circle : AnswerChoice.cross,
    );
  }

  void close() => _container.dispose();
}

void main() {
  late FakeBackend backend;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend()..userId = 'user';
  });

  Future<List<_Device>> openDevices(WidgetTester tester, int count) async {
    final devices = [for (var i = 0; i < count; i += 1) _Device(backend)];
    for (final device in devices) {
      addTearDown(device.close);
    }
    await tester.pump(const Duration(seconds: 5));
    return devices;
  }

  /// Switches to another tab and back on all devices.
  Future<void> hideAndShow(WidgetTester tester) async {
    await hideAndShowPage(tester, duration: const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
  }

  PracticeDraft draft(String sessionId, int index) => PracticeDraft(
    sessionId: sessionId,
    currentIndex: index,
    answers: const {},
    savedAt: DateTime.now(),
  );

  testWidgets('two devices keep the changes of each other', (tester) async {
    backend.saveFromOtherDevice(
      'user',
      (store) => store
          .toggleFavorite(stageId: 'karimen', questionId: 'old')
          .saveDraft(draft('old', 1)),
    );
    final [phone, computer] = await openDevices(tester, 2);

    phone
      ..answer('q1')
      ..answer('shared')
      ..controller.removeDraft('old');
    await tester.pump(const Duration(seconds: 5));
    computer
      ..answer('q2')
      ..answer('shared', isCorrect: false)
      ..controller.setFavorite(
        stageId: 'karimen',
        questionId: 'old',
        isFavorite: false,
      );
    await tester.pump(const Duration(seconds: 5));

    for (final store in [backend.storeOf('user'), computer.progress]) {
      expect(store.byQuestion.keys, unorderedEquals(['q1', 'q2', 'shared']));
      final shared = store.byQuestion['shared']!;
      expect(shared.attempts, 2);
      expect(shared.correctCount, 1);
      expect(shared.wrongCount, 1);
      expect(shared.lastWasCorrect, isFalse);
      expect(store.drafts, isEmpty);
      expect(store.favoritesForStage('karimen'), isEmpty);
    }
  });

  testWidgets('a page shows the changes of other devices when it returns', (
    tester,
  ) async {
    final [phone, computer] = await openDevices(tester, 2);
    // A visible page that loses the focus is inactive, but not hidden.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    phone.answer('q1');
    await tester.pump(const Duration(seconds: 5));
    expect(computer.progress.byQuestion, isEmpty);

    final uploads = backend.uploadCount;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));

    expect(computer.progress.byQuestion, contains('q1'));
    expect(backend.uploadCount, uploads);
  });

  testWidgets('an answer counts once when the response gets lost', (
    tester,
  ) async {
    final [phone, computer] = await openDevices(tester, 2);
    backend.lostResponseRate = 1;
    phone.answer('q1');
    await tester.pump(const Duration(seconds: 2));
    expect(backend.storeOf('user').byQuestion['q1']!.attempts, 1);
    backend.lostResponseRate = 0;
    // Saves on top of the version that the phone does not know about yet.
    computer.answer('q1');
    await tester.pump(const Duration(seconds: 2));
    expect(backend.storeOf('user').byQuestion['q1']!.attempts, 2);
    phone.answer('q1');
    await tester.pump(const Duration(seconds: 10));

    expect(backend.storeOf('user').byQuestion['q1']!.attempts, 3);
    expect(phone.progress.byQuestion['q1']!.attempts, 3);
  });

  testWidgets('saving works with a server that does not check versions', (
    tester,
  ) async {
    backend.checksVersion = false;
    final [phone] = await openDevices(tester, 1);
    phone.answer('q1');
    await tester.pump(const Duration(seconds: 5));
    phone.answer('q2');
    await tester.pump(const Duration(seconds: 5));

    expect(backend.storeOf('user').byQuestion, hasLength(2));
  });

  const seedCount = int.fromEnvironment('SYNC_SEEDS', defaultValue: 20);
  for (var seed = 1; seed <= seedCount; seed += 1) {
    testWidgets('devices agree after random changes, seed $seed', (
      tester,
    ) async {
      final random = Random(seed);
      backend = FakeBackend(random: Random(seed + 1000))..userId = 'user';
      final devices = await openDevices(tester, 3);

      final attempts = <String, int>{};
      final correctCounts = <String, int>{};
      final lastResults = <String, bool>{};
      final favorites = <String>{};
      final drafts = <String, int>{};
      final recordIds = <String>{};
      final comments = <String>{};
      void count(String questionId, bool isCorrect) {
        attempts.update(questionId, (value) => value + 1, ifAbsent: () => 1);
        correctCounts.update(
          questionId,
          (value) => value + (isCorrect ? 1 : 0),
          ifAbsent: () => isCorrect ? 1 : 0,
        );
        lastResults[questionId] = isCorrect;
      }

      for (var step = 0; step < 150; step += 1) {
        final deviceIndex = random.nextInt(devices.length);
        final device = devices[deviceIndex];
        final questionId = 'q${random.nextInt(8)}';
        // Only one device changes it, so the last change is the result.
        final ownId = '$deviceIndex-${random.nextInt(4)}';
        final flag = random.nextBool();
        void ignoreErrors(Future<void> change) =>
            change.catchError((Object _) {});
        switch (random.nextInt(12)) {
          case < 4:
            device.answer(questionId, isCorrect: flag);
            count(questionId, flag);
          case 4:
            final id = 'record-$step';
            ignoreErrors(
              device.controller.completeSession(
                PracticeRecord(
                  id: id,
                  sessionId: ownId,
                  title: '',
                  subtitle: '',
                  mode: 'exam',
                  completedAt: DateTime.now(),
                  answers: const [],
                ),
                answers: [
                  (
                    questionId: questionId,
                    selectedAnswer: AnswerChoice.circle,
                    correctAnswer: AnswerChoice.circle,
                    isCorrect: flag,
                  ),
                ],
              ),
            );
            count(questionId, flag);
            recordIds.add(id);
            drafts.remove(ownId);
          case 5:
            ignoreErrors(
              device.controller.setFavorite(
                stageId: 'karimen',
                questionId: ownId,
                isFavorite: flag,
              ),
            );
            flag ? favorites.add(ownId) : favorites.remove(ownId);
          case 6:
            ignoreErrors(device.controller.saveDraft(draft(ownId, step)));
            drafts[ownId] = step;
          case 7:
            ignoreErrors(device.controller.removeDraft(ownId));
            drafts.remove(ownId);
          case 8:
            ignoreErrors(
              device.controller.addComment(
                questionId: questionId,
                text: 'comment $step',
                authorLabel: '',
              ),
            );
            comments.add('comment $step');
          case 9:
            final shown = [
              for (final list in device.progress.commentsByQuestion.values)
                ...list,
            ];
            if (shown.isNotEmpty) {
              final comment = shown[random.nextInt(shown.length)];
              ignoreErrors(
                device.controller.removeComment(
                  questionId: comment.questionId,
                  commentId: comment.id,
                ),
              );
              comments.remove(comment.text);
            }
          case 10:
            backend
              ..failureRate = const [0.0, 0.0, 0.4, 1.0][random.nextInt(4)]
              ..lostResponseRate = const [0.0, 0.0, 0.5][random.nextInt(3)]
              ..maxLatency = Duration(
                milliseconds: const [50, 500, 4000][random.nextInt(3)],
              );
          default:
            if (random.nextInt(4) == 0) {
              await hideAndShow(tester);
            }
        }
        await tester.pump(Duration(milliseconds: random.nextInt(2500)));
      }

      backend
        ..failureRate = 0
        ..lostResponseRate = 0;
      for (var i = 0; i < 100; i += 1) {
        await tester.pump(const Duration(seconds: 5));
      }
      await hideAndShow(tester);

      for (final store in [
        backend.storeOf('user'),
        for (final device in devices) device.progress,
      ]) {
        expect({
          for (final question in store.byQuestion.values)
            question.questionId: question.attempts,
        }, attempts);
        expect({
          for (final question in store.byQuestion.values)
            question.questionId: question.correctCount,
        }, correctCounts);
        expect({
          for (final question in store.byQuestion.values)
            question.questionId: question.lastWasCorrect,
        }, lastResults);
        expect(store.favoritesForStage('karimen'), favorites);
        expect({
          for (final draft in store.drafts.values)
            draft.sessionId: draft.currentIndex,
        }, drafts);
        expect({for (final record in store.records) record.id}, recordIds);
        final shownComments = store.commentsByQuestion.values.expand(
          (list) => list,
        );
        expect({for (final comment in shownComments) comment.text}, comments);
        expect(store.encode(), backend.storeOf('user').encode());
      }
    });
  }
}
