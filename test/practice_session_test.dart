import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:japan_driver/app.dart';
import 'package:japan_driver/models/answer_choice.dart';
import 'package:japan_driver/models/practice_draft.dart';
import 'package:japan_driver/models/practice_record.dart';
import 'package:japan_driver/models/progress_store.dart';
import 'package:japan_driver/models/question_bank.dart';
import 'package:japan_driver/repositories/question_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

const _examLocation =
    '/practice/karimen_test?workbook=1&mode=exam&stage=karimen&section=exam';
const _examSession = 'karimen_test|exam|workbook:1';
const _practiceLocation =
    '/practice/karimen_1to1?workbook=1&mode=instant&stage=karimen&section=one-to-one';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<QuestionBank> banks;
  late FakeBackend backend;

  setUpAll(() async {
    banks = shortenBanks(await const QuestionRepository().loadBanks());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend()..userId = 'user';
  });

  List<DriverQuestion> questionsOf(String bankId) => [
    for (final question
        in banks.singleWhere((bank) => bank.id == bankId).questions)
      if (question.workbookDisplayNo == 1) question,
  ];

  void store(ProgressStore store) => backend.documents['user'] = store.encode();

  ProgressStore withAnswers(
    Iterable<DriverQuestion> questions, {
    bool isCorrect = true,
  }) => questions.fold(
    ProgressStore.empty(),
    (store, question) => store.recordAnswer(
      questionId: question.canonicalId,
      selectedAnswer: question.answer,
      correctAnswer: question.answer,
      isCorrectOverride: isCorrect,
    ),
  );

  Future<ProviderContainer> open(WidgetTester tester, String location) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1200, 1600);
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        ...backend.overrides(banks: banks),
        routerProvider.overrideWith((ref) => createRouter(location)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const JapanDriverApp(),
      ),
    );
    return container;
  }

  Future<void> wait(WidgetTester tester, [int seconds = 3]) async {
    for (var i = 0; i < seconds * 2; i += 1) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('opening an exam directly keeps the saved progress', (
    tester,
  ) async {
    store(withAnswers(questionsOf('karimen_1to1')));
    final questionCounts = <int>[];
    backend
      ..extraLoadTime = const Duration(seconds: 15)
      ..onUpload = (userId, before, after) {
        questionCounts.add(after.byQuestion.length);
      };

    await open(tester, _examLocation);
    await wait(tester, 40);

    expect(questionCounts, isNotEmpty);
    expect(questionCounts, everyElement(questionsOf('karimen_1to1').length));
    expect(backend.storeOf('user').drafts, contains(_examSession));
    await close(tester);
  });

  testWidgets('nothing is uploaded while the progress cannot be loaded', (
    tester,
  ) async {
    store(withAnswers(questionsOf('karimen_1to1')));
    backend.failureRate = 1;

    await open(tester, _practiceLocation);
    await wait(tester, 10);
    await tester.tap(find.text('最初から始める'));
    await wait(tester, 1);
    await tester.tap(find.text('○').first);
    await wait(tester);
    expect(backend.uploadCount, 0);

    backend.failureRate = 0;
    await wait(tester, 60);
    final attempts = backend
        .storeOf('user')
        .byQuestion[questionsOf('karimen_1to1').first.canonicalId]!
        .attempts;
    expect(attempts, 2);
    expect(
      backend.storeOf('user').byQuestion,
      hasLength(questionsOf('karimen_1to1').length),
    );
    await close(tester);
  });

  testWidgets('a reloaded exam continues from its draft', (tester) async {
    final questions = questionsOf('karimen_test');
    store(
      ProgressStore.empty().saveDraft(
        PracticeDraft(
          sessionId: _examSession,
          currentIndex: 2,
          answers: {
            0: {0: AnswerChoice.values.first},
            1: {0: AnswerChoice.values.last},
            // The question bank had more questions when this was saved.
            999: {0: AnswerChoice.values.first},
          },
          savedAt: DateTime.now(),
          remainingSeconds: 600,
        ),
      ),
    );

    await open(tester, _examLocation);
    await wait(tester);

    expect(find.text('3 / ${questions.length}'), findsWidgets);
    expect(find.text('2 / ${questions.length}'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a discarded exam does not come back', (tester) async {
    await open(tester, _examLocation);
    await wait(tester, 12);
    expect(backend.storeOf('user').drafts, contains(_examSession));

    backend.maxLatency = const Duration(seconds: 5);
    await tester.tap(find.byTooltip('終了'));
    await wait(tester, 1);
    await tester.tap(find.text('保存しない'));
    await wait(tester, 30);

    expect(backend.storeOf('user').drafts, isEmpty);
    await close(tester);
  });

  testWidgets('finishing with a double tap saves one record', (tester) async {
    final container = await open(tester, '/stage/karimen/one-to-one');
    container.read(routerProvider).push(_practiceLocation);
    await wait(tester);
    final count = questionsOf('karimen_1to1').length;
    for (var i = 0; i < count; i += 1) {
      await tester.tap(find.text('○').first);
      await tester.pump();
      if (i < count - 1) {
        await tester.tap(find.text('次へ'));
        await tester.pump();
      }
    }

    await tester.tap(find.text('完了'));
    await tester.tap(find.text('完了'), warnIfMissed: false);
    await wait(tester, 5);

    expect(backend.storeOf('user').records, hasLength(1));
    expect(
      container.read(routerProvider).state.uri.path,
      '/stage/karimen/one-to-one',
    );
    await close(tester);
  });

  testWidgets('removing a favorite keeps the answers at their questions', (
    tester,
  ) async {
    final questions = questionsOf('karimen_1to1');
    var progress = ProgressStore.empty();
    for (final question in questions) {
      progress = progress.toggleFavorite(
        stageId: 'karimen',
        questionId: question.canonicalId,
      );
    }
    store(progress);

    await open(tester, '/favorites/karimen');
    await wait(tester);
    await tester.tap(find.text('○').first);
    await tester.pump();
    expect(find.text('未回答'), findsNothing);
    await tester.tap(find.byTooltip('お気に入りから削除'));
    await wait(tester);

    expect(find.byTooltip('お気に入りに追加'), findsOneWidget);
    expect(find.text('1 / ${questions.length}'), findsWidgets);
    await tester.tap(find.text('次へ'));
    await wait(tester, 1);
    expect(find.text('未回答'), findsOneWidget);
    expect(
      backend.storeOf('user').favoritesForStage('karimen'),
      hasLength(questions.length - 1),
    );
    await close(tester);
  });

  testWidgets('wrong review opened directly waits for the progress', (
    tester,
  ) async {
    final questions = questionsOf('karimen_1to1');
    store(withAnswers(questions, isCorrect: false));
    backend.maxLatency = const Duration(seconds: 2);

    await open(tester, '/review/wrong');
    for (var i = 0; i < 20; i += 1) {
      await wait(tester, 1);
      expect(find.text('間違いはありません'), findsNothing);
    }

    expect(find.text('1 / ${questions.length}'), findsWidgets);
    await close(tester);
  });

  testWidgets('a change is uploaded again after the connection returns', (
    tester,
  ) async {
    await open(tester, _practiceLocation);
    await wait(tester);
    backend.failureRate = 1;
    await tester.tap(find.text('○').first);
    await wait(tester, 10);
    expect(backend.storeOf('user').byQuestion, isEmpty);

    backend.failureRate = 0;
    await wait(tester, 60);
    expect(backend.storeOf('user').byQuestion, hasLength(1));
    await close(tester);
  });

  testWidgets('a tall screen shows all answers of a record', (tester) async {
    final questions = banks
        .singleWhere((bank) => bank.id == 'karimen_1to1')
        .questions
        .take(20)
        .toList();
    store(
      ProgressStore.empty().addRecord(
        PracticeRecord(
          id: 'record',
          sessionId: 'karimen_1to1|instant|workbook:1',
          title: '',
          subtitle: '',
          mode: 'instant',
          completedAt: DateTime(2026),
          answers: [
            for (final question in questions)
              PracticeRecordAnswer(
                questionId: question.canonicalId,
                selectedAnswer: null,
                correctAnswer: question.answer,
              ),
          ],
        ),
      ),
    );

    await open(tester, '/records/record');
    tester.view.physicalSize = const Size(1200, 20000);
    await wait(tester);

    expect(find.text('問${questions.length}'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the settings can be reached on a phone on its side', (
    tester,
  ) async {
    await open(tester, '/');
    tester.view.physicalSize = const Size(640, 320);
    await wait(tester);
    await tester.tap(find.byTooltip('設定'));
    await wait(tester, 1);
    await tester.ensureVisible(find.text('Hiển thị bản dịch tiếng Việt'));
    await tester.pump();
    await tester.tap(find.text('Hiển thị bản dịch tiếng Việt'));
    await wait(tester, 1);

    final settings = jsonDecode(
      (await SharedPreferences.getInstance()).getString(
        'japan_driver_settings_v1',
      )!,
    );
    expect((settings as Map)['showVietnamese'], isTrue);
    await close(tester);
  });
}
