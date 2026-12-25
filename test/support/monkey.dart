import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:japan_driver/app.dart';
import 'package:japan_driver/models/practice_record.dart';
import 'package:japan_driver/models/progress_store.dart';
import 'package:japan_driver/models/question_bank.dart';
import 'package:japan_driver/models/question_comment.dart';
import 'package:japan_driver/providers.dart';
import 'package:japan_driver/screens/practice_screen.dart';

import 'fake_backend.dart';
import 'page_visibility.dart';

/// Uses the app at random and looks for errors, lost data and stuck screens.
///
/// The same seed always makes the same steps, so a failure can be repeated.
class Monkey {
  Monkey(this.tester, {required this.seed, required this.banks})
    : random = Random(seed),
      backend = FakeBackend(random: Random(seed + 1));

  static const _viewSizes = [
    Size(320, 568),
    Size(390, 844),
    Size(844, 390),
    Size(820, 1180),
    Size(1440, 900),
    Size(2560, 2160),
  ];

  static const _startLocations = [
    '/',
    '/',
    '/stage/karimen/one-to-one',
    '/stage/sotsuken/exam',
    '/practice/karimen_1to1?workbook=1&mode=instant&stage=karimen&section=one-to-one',
    '/practice/karimen_test?workbook=1&mode=exam&stage=karimen&section=exam',
    '/practice/sotsuken_test?workbook=1&mode=exam&stage=sotsuken&section=exam',
    '/practice/curriculum_stage2?chapter=1&mode=instant',
    '/review/wrong',
    '/favorites/karimen',
    '/records',
    '/stats',
  ];

  final WidgetTester tester;
  final int seed;
  final List<QuestionBank> banks;
  final Random random;
  final FakeBackend backend;

  /// What went wrong, with the last steps before it.
  final List<String> problems = [];
  final List<String> steps = [];

  late ProviderContainer _container;
  final Map<String, Set<int>> _runnersBySession = {};
  final Set<String> _reportedPages = {};
  int _allowedDraftRemovals = 0;
  int _allowedFavoriteRemovals = 0;
  int _allowedCommentRemovals = 0;

  Future<void> run({int stepCount = 150}) {
    final done = Completer<void>();
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      _report(
        '${details.exception}'.split('\n').take(4).join(' '),
        details.stack,
      );
    };
    runZonedGuarded(() async {
      try {
        await _run(stepCount);
      } finally {
        FlutterError.onError = previousOnError;
        if (!done.isCompleted) {
          done.complete();
        }
      }
    }, (error, stack) => _report('Uncaught: $error', stack));
    return done.future;
  }

  void _report(String problem, [StackTrace? stack]) {
    final frame = '${stack ?? ''}'
        .split('\n')
        .where((line) => line.contains('package:japan_driver/'))
        .take(3)
        .map((line) => line.trim())
        .join(' <- ');
    problems.add(
      'seed $seed, step ${steps.length}: $problem'
      '${frame.isEmpty ? '' : '\n    at $frame'}'
      '\n    after ${steps.reversed.take(6).toList().reversed.join(' > ')}',
    );
  }

  Future<void> _run(int stepCount) async {
    backend
      ..onUpload = _checkUpload
      ..userId = random.nextInt(5) == 0 ? null : 'user'
      ..documents['user'] = jsonEncode(_initialStore().toJson());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _pick(_viewSizes);
    await _open(_pick(_startLocations));

    for (var i = 0; i < stepCount; i += 1) {
      await _step();
      _noteRunner();
      _checkPages();
    }

    await _settleAndCompare();
    await tester.pumpWidget(const SizedBox());
    _container.dispose();
    await tester.pump(const Duration(minutes: 2));
    tester.view.reset();
  }

  ProgressStore _initialStore() {
    var store = ProgressStore.empty();
    for (final bank in banks) {
      for (final question in bank.questions) {
        if (random.nextInt(60) != 0) {
          continue;
        }
        store = store.recordAnswer(
          questionId: question.canonicalId,
          selectedAnswer: question.answer,
          correctAnswer: question.answer,
          isCorrectOverride: random.nextBool(),
        );
        final stageId = switch (bank.id) {
          'karimen_1to1' || 'karimen_test' => 'karimen',
          'sotsuken_1to1' || 'sotsuken_test' => 'sotsuken',
          _ => null,
        };
        if (stageId != null && random.nextBool()) {
          store = store.toggleFavorite(
            stageId: stageId,
            questionId: question.canonicalId,
          );
        }
      }
    }
    return store;
  }

  Future<void> _open(String location) async {
    steps.add('open $location');
    _container = ProviderContainer(
      overrides: [
        ...backend.overrides(banks: banks),
        // A browser opens the app at the address of the page.
        routerProvider.overrideWith((ref) => createRouter(location)),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: _container,
        child: const JapanDriverApp(),
      ),
    );
    await tester.pump();
  }

  String get _location => _container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  Future<void> _step() async {
    switch (random.nextInt(100)) {
      case < 62:
        await _tapControl();
      case < 66:
        final size = tester.view.physicalSize;
        final point = Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        );
        steps.add('tap at ${point.dx.round()},${point.dy.round()}');
        await tester.tapAt(point);
      case < 78:
        final distance = (random.nextDouble() - 0.6) * 1600;
        steps.add('scroll ${distance.round()}');
        await tester.flingFrom(
          tester.view.physicalSize.center(Offset.zero),
          Offset(0, distance == 0 ? 1 : distance),
          1500,
        );
      case < 83:
        steps.add('back');
        await tester.binding.handlePopRoute();
      case < 87:
        await _reload();
      case < 90:
        tester.view.physicalSize = _pick(_viewSizes);
        steps.add('resize to ${tester.view.physicalSize}');
      case < 93:
        await _typeText();
      case < 96:
        backend.failureRate = _pick([0, 0, 0.3, 1]);
        backend.lostResponseRate = _pick([0, 0, 0.3]);
        backend.maxLatency = _pick(const [
          Duration(milliseconds: 100),
          Duration(milliseconds: 800),
          Duration(seconds: 5),
        ]);
        steps.add(
          'network: ${backend.failureRate} fail, '
          '${backend.lostResponseRate} lost, '
          '${backend.maxLatency.inMilliseconds} ms',
        );
      case < 97 when random.nextBool():
        _saveFromOtherDevice();
      case < 97:
        steps.add('wait 31 minutes');
        await tester.pump(const Duration(minutes: 31));
      case < 98:
        await _settleAndCompare();
      case < 99:
        steps.add('hide and show');
        await hideAndShowPage(tester);
      default:
        steps.add('wait');
        await tester.pump(const Duration(seconds: 3));
    }
    await tester.pump();
    await tester.pump(Duration(milliseconds: random.nextInt(700)));
  }

  /// Taps a control that is on the screen and can be tapped, sometimes twice.
  Future<void> _tapControl() async {
    final screen = Offset.zero & tester.view.physicalSize;
    final targets = <(Offset, Element)>[];
    for (final element in find.byType(InkWell).evaluate()) {
      if ((element.widget as InkWell).onTap == null) {
        continue;
      }
      final box = element.renderObject;
      if (box is! RenderBox || !box.attached || !box.hasSize) {
        continue;
      }
      final center = box.localToGlobal(box.size.center(Offset.zero));
      if (!screen.contains(center)) {
        continue;
      }
      final hits = tester.hitTestOnBinding(center).path;
      if (hits.any((entry) => _isInside(entry.target, box))) {
        targets.add((center, element));
      }
    }
    if (targets.isEmpty) {
      steps.add('nothing to tap');
      return;
    }
    // The answer sheet has up to 100 cells, so pick by label first.
    final byLabel = <String, List<(Offset, String)>>{};
    for (final (center, element) in targets) {
      final label = _labelOf(element);
      final group = RegExp(r'^\d+$').hasMatch(label) ? 'cell' : label;
      byLabel.putIfAbsent(group, () => []).add((center, label));
    }
    final (center, label) = _pick(_pick(byLabel.values.toList()));
    if (const {'保存しない', '提出', '完了', '最初から始める'}.contains(label)) {
      _allowedDraftRemovals += 1;
    }
    if (label == 'お気に入りから削除') {
      _allowedFavoriteRemovals += 1;
    }
    if (label == '削除') {
      _allowedCommentRemovals += 1;
    }
    final isDouble = random.nextInt(6) == 0;
    final isSlowDouble = isDouble && random.nextBool();
    steps.add('${isDouble ? 'double tap' : 'tap'} [$label]');
    final pageCount = _pages.length;
    await tester.tapAt(center);
    if (isSlowDouble) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    if (isDouble) {
      await tester.tapAt(center);
    }
    await tester.pump();
    if (!isSlowDouble && _pages.length < pageCount - 1) {
      _report('[$label] closed ${pageCount - _pages.length} pages');
    }
  }

  bool _isInside(Object target, RenderObject box) {
    if (target is! RenderObject) {
      return false;
    }
    for (RenderObject? node = target; node != null; node = node.parent) {
      if (node == box) {
        return true;
      }
    }
    return false;
  }

  String _labelOf(Element element) {
    final tooltip = element
        .findAncestorWidgetOfExactType<IconButton>()
        ?.tooltip;
    if (tooltip != null) {
      return tooltip;
    }
    String? text;
    void visit(Element child) {
      final widget = child.widget;
      if (text == null && widget is Text && widget.data != null) {
        text = widget.data;
      }
      if (text == null) {
        child.visitChildren(visit);
      }
    }

    element.visitChildren(visit);
    return text ?? 'no label';
  }

  Future<void> _typeText() async {
    final fields = find.byType(EditableText);
    if (fields.evaluate().isEmpty) {
      return;
    }
    steps.add('type a comment');
    await tester.enterText(
      fields.first,
      _pick(['メモ', 'long ' * 80, '<b>&"\'😀', '   ']),
    );
  }

  /// Uses the app on a second device, which has the newest progress.
  void _saveFromOtherDevice() {
    steps.add('save from another device');
    final bank = _pick(banks);
    final question = _pick(bank.questions);
    final now = DateTime.now();
    backend.saveFromOtherDevice('user', (store) {
      final next = store
          .recordAnswer(
            questionId: question.canonicalId,
            selectedAnswer: question.answer,
            correctAnswer: question.answer,
            isCorrectOverride: random.nextBool(),
          )
          .addRecord(
            PracticeRecord(
              id: 'other-${now.microsecondsSinceEpoch}',
              sessionId: 'other',
              title: '',
              subtitle: '',
              mode: 'instant',
              completedAt: now,
              answers: const [],
            ),
          );
      return next.addComment(
        QuestionComment(
          id: 'other-${now.microsecondsSinceEpoch}',
          questionId: question.canonicalId,
          text: 'メモ',
          authorLabel: 'user',
          createdAt: now,
        ),
      );
    });
  }

  /// Closes the page and opens the same address, like a browser refresh.
  Future<void> _reload() async {
    final location = _location;
    await tester.pumpWidget(const SizedBox());
    _container.dispose();
    backend.closePage();
    await _open(location);
  }

  /// The addresses of the open pages, from the first to the visible one.
  List<String> get _pages => [
    for (final match
        in _container
            .read(routerProvider)
            .routerDelegate
            .currentConfiguration
            .matches)
      '${match is ImperativeRouteMatch ? match.matches.uri : match.matchedLocation}',
  ];

  /// Two taps in a row must not open the same page twice.
  void _checkPages() {
    final pages = _pages;
    for (var i = 1; i < pages.length; i += 1) {
      if (pages[i] == pages[i - 1] && _reportedPages.add(pages[i])) {
        _report('${pages[i]} is open twice');
      }
    }
  }

  void _noteRunner() {
    for (final element in find.byType(QuestionPracticeRunner).evaluate()) {
      final state = (element as StatefulElement).state;
      _runnersBySession
          .putIfAbsent(
            state.widget is QuestionPracticeRunner
                ? (state.widget as QuestionPracticeRunner).sessionId
                : '',
            () => {},
          )
          .add(identityHashCode(state));
    }
  }

  /// An upload replaces the whole document, so it must hold everything that
  /// the user did not remove.
  void _checkUpload(String userId, ProgressStore before, ProgressStore after) {
    _noteRunner();
    final lostAnswers = before.byQuestion.entries
        .where(
          (entry) =>
              (after.byQuestion[entry.key]?.attempts ?? 0) <
              entry.value.attempts,
        )
        .length;
    if (lostAnswers > 0) {
      _report(
        'An upload removed the answers of $lostAnswers of '
        '${before.byQuestion.length} questions',
      );
    }
    final recordIds = {for (final record in after.records) record.id};
    final lostRecords = before.records
        .where((record) => !recordIds.contains(record.id))
        .length;
    if (lostRecords > 0 && after.records.length < 200) {
      _report('An upload removed $lostRecords records');
    }
    int favoriteCount(ProgressStore store) => store
        .favoriteQuestionIdsByStage
        .values
        .fold(0, (sum, ids) => sum + ids.length);
    final lostFavorites = favoriteCount(before) - favoriteCount(after);
    if (lostFavorites > _allowedFavoriteRemovals * 2) {
      _report('An upload removed $lostFavorites favorites');
    }
    int commentCount(ProgressStore store) => store.commentsByQuestion.values
        .fold(0, (sum, comments) => sum + comments.length);
    if (commentCount(before) - commentCount(after) >
        _allowedCommentRemovals * 2) {
      _report('An upload removed comments');
    }
    for (final draft in before.drafts.values) {
      final next = after.drafts[draft.sessionId];
      if ((next?.answers.length ?? 0) < draft.answers.length &&
          _allowedDraftRemovals == 0 &&
          after.records.length == before.records.length &&
          !steps.contains('wait 31 minutes')) {
        _report(
          'An upload removed ${draft.answers.length - (next?.answers.length ?? 0)} '
          'answers from the draft ${draft.sessionId}',
        );
      }
    }
    for (final MapEntry(key: sessionId, value: runners)
        in _runnersBySession.entries) {
      final saved = after.records
          .where((record) => record.sessionId == sessionId)
          .length;
      final savedBefore = before.records
          .where((record) => record.sessionId == sessionId)
          .length;
      if (saved > runners.length && saved > savedBefore) {
        _report('$saved records for ${runners.length} runs of $sessionId');
      }
    }
  }

  /// With a good network and some time, nothing may still load and the server
  /// must hold what the app shows.
  Future<void> _settleAndCompare() async {
    steps.add('settle');
    backend
      ..failureRate = 0
      ..lostResponseRate = 0
      ..maxLatency = const Duration(milliseconds: 100);
    // The app waits up to 4 minutes before it uploads again after errors.
    for (var i = 0; i < 100; i += 1) {
      await tester.pump(const Duration(seconds: 3));
    }
    // Shows what the other device saved.
    await hideAndShowPage(tester);
    await tester.pump(const Duration(seconds: 3));
    final spinners = find
        .byWidgetPredicate(
          (widget) => widget is ProgressIndicator && widget.value == null,
        )
        .evaluate()
        .length;
    if (spinners > 0) {
      _report('Still loading after 5 minutes at $_location');
    }
    final userId = backend.userId;
    final progress = _container.read(progressControllerProvider);
    // A page that does not show the progress does not load it.
    if (userId != null && !progress.isLoading) {
      final shown = progress.value;
      Map<String, Object?> comparable(ProgressStore? store) =>
          (jsonDecode((store ?? ProgressStore.empty()).encode())
                as Map<String, Object?>)
            ..remove('drafts');
      if (jsonEncode(comparable(shown)) !=
          jsonEncode(comparable(backend.storeOf(userId)))) {
        _report('The server does not have what the app shows');
      }
    }
  }

  T _pick<T>(List<T> values) => values[random.nextInt(values.length)];
}
