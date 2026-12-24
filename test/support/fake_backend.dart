import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:japan_driver/models/account_user.dart';
import 'package:japan_driver/models/progress_store.dart';
import 'package:japan_driver/models/question_bank.dart';
import 'package:japan_driver/models/question_translation.dart';
import 'package:japan_driver/models/translation_language.dart';
import 'package:japan_driver/providers.dart';
import 'package:japan_driver/repositories/account_repository.dart';
import 'package:japan_driver/repositories/progress_repository.dart';
import 'package:japan_driver/repositories/question_repository.dart';
import 'package:japan_driver/repositories/translation_repository.dart';

/// The progress API in memory. It keeps what the real server keeps: the last
/// document that each user uploaded.
class FakeBackend {
  FakeBackend({Random? random}) : random = random ?? Random(1);

  final Random random;

  /// The stored document of each user, as JSON text.
  final Map<String, String> documents = {};

  /// The signed-in user. It outlives a page reload, like a Firebase session.
  String? userId;

  /// The longest time that a request or a file takes.
  Duration maxLatency = const Duration(milliseconds: 300);

  /// Extra time to load the progress.
  Duration extraLoadTime = Duration.zero;

  /// The share of progress requests that fail, from 0 to 1.
  double failureRate = 0;

  int uploadCount = 0;

  /// Called for each upload with the previous and the new document.
  void Function(String userId, ProgressStore before, ProgressStore after)?
  onUpload;

  final _userChanges = StreamController<String?>.broadcast();

  ProgressStore storeOf(String userId) =>
      ProgressStore.decode(documents[userId]);

  void signIn(String id) => _userChanges.add(userId = id);

  void signOut() => _userChanges.add(userId = null);

  Future<void> delay() => Future<void>.delayed(
    maxLatency * random.nextDouble() + const Duration(milliseconds: 1),
  );

  int _pageNumber = 0;

  /// Stops the open requests, like a browser that closes the page.
  void closePage() => _pageNumber += 1;

  Future<http.Response> _handle(http.Request request) async {
    final pageNumber = _pageNumber;
    await delay();
    if (pageNumber != _pageNumber) {
      throw http.ClientException('The page was closed', request.url);
    }
    if (random.nextDouble() < failureRate) {
      if (random.nextBool()) {
        throw http.ClientException('Failed to fetch', request.url);
      }
      return http.Response('Bad gateway', 502);
    }
    final id = request.headers['Authorization']!.replaceFirst('Bearer ', '');
    if (request.method == 'GET') {
      await Future<void>.delayed(extraLoadTime);
      final document = documents[id];
      return document == null
          ? http.Response('{}', 404)
          : http.Response.bytes(utf8.encode('{"data":$document}'), 200);
    }
    uploadCount += 1;
    final data = (jsonDecode(request.body) as Map)['data'];
    final before = storeOf(id);
    documents[id] = jsonEncode(data);
    onUpload?.call(id, before, storeOf(id));
    return http.Response('{}', 200);
  }

  /// Makes the app use this backend.
  List<Override> overrides({required List<QuestionBank> banks}) {
    final account = _FakeAccountRepository(this);
    return [
      accountRepositoryProvider.overrideWithValue(account),
      progressRepositoryProvider.overrideWithValue(
        ProgressRepository(
          idTokenProvider: account.getIdToken,
          client: MockClient(_handle),
        ),
      ),
      questionRepositoryProvider.overrideWithValue(
        _FakeQuestionRepository(this, banks),
      ),
      translationRepositoryProvider.overrideWithValue(
        _FakeTranslationRepository(this),
      ),
    ];
  }
}

class _FakeAccountRepository extends AccountRepository {
  const _FakeAccountRepository(this._backend);

  final FakeBackend _backend;

  AccountUser? _user(String? id) => id == null
      ? null
      : AccountUser(
          id: id,
          email: '$id@example.com',
          displayName: id,
          photoUrl: null,
        );

  @override
  bool get isConfigured => true;

  @override
  Stream<AccountUser?> authStateChanges() async* {
    await _backend.delay();
    yield _user(_backend.userId);
    yield* _backend._userChanges.stream.map(_user);
  }

  @override
  Future<void> signInWithGoogle() async {
    await _backend.delay();
    if (_backend.random.nextDouble() < _backend.failureRate) {
      throw const AccountAuthException('ログインできませんでした。');
    }
    _backend.signIn('user');
  }

  @override
  Future<void> signOut() async {
    await _backend.delay();
    _backend.signOut();
  }

  @override
  Future<String> getIdToken({bool forceRefresh = false}) async {
    return _backend.userId ??
        (throw const AccountAuthException('アカウント連携が必要です。'));
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  const _FakeQuestionRepository(this._backend, this._banks);

  final FakeBackend _backend;
  final List<QuestionBank> _banks;

  @override
  Future<QuestionBank> loadBank(String bankId) async {
    await _backend.delay();
    return _banks.firstWhere(
      (bank) => bank.id == bankId,
      orElse: () => throw ArgumentError.value(bankId, 'bankId'),
    );
  }

  @override
  Future<QuestionBankSummary> loadBankSummary(String bankId) async {
    final summaries = await loadBankSummaries();
    return summaries.firstWhere((summary) => summary.id == bankId);
  }

  @override
  Future<List<QuestionBankSummary>> loadBankSummaries() async {
    await _backend.delay();
    return [for (final bank in _banks) _summaryOf(bank)];
  }
}

QuestionBankSummary _summaryOf(QuestionBank bank) {
  Map<int, List<String>> groupBy(
    Iterable<int> Function(DriverQuestion question) keys,
  ) {
    final groups = <int, List<String>>{};
    for (final question in bank.questions) {
      for (final key in keys(question)) {
        groups.putIfAbsent(key, () => []).add(question.canonicalId);
      }
    }
    return groups;
  }

  return QuestionBankSummary(
    id: bank.id,
    title: bank.title,
    subtitle: bank.subtitle,
    hasChapters: bank.hasChapters,
    questionIds: [for (final question in bank.questions) question.canonicalId],
    workbooks: [
      for (final entry in groupBy(
        (question) => [?question.workbookDisplayNo],
      ).entries)
        WorkbookSummary(number: entry.key, questionIds: entry.value),
    ],
    chapters: [
      if (bank.hasChapters)
        for (final entry in groupBy(
          (question) => question.chapterNumbers,
        ).entries)
          ChapterSummary(
            number: entry.key,
            name: bank.chapters
                .firstWhere((chapter) => chapter.number == entry.key)
                .name,
            questionIds: entry.value,
          ),
    ],
    rangeSteps: [
      for (final entry in groupBy((question) => [?question.rangeStep]).entries)
        RangeStepSummary(step: entry.key, questionIds: entry.value),
    ],
  );
}

class _FakeTranslationRepository extends TranslationRepository {
  _FakeTranslationRepository(this._backend) : super(useLocalCache: false);

  final FakeBackend _backend;

  @override
  Future<QuestionTranslation?> getQuestionTranslation(
    DriverQuestion question, {
    required TranslationLanguage language,
    required bool generateIfMissing,
  }) async {
    await _backend.delay();
    if (_backend.random.nextDouble() < _backend.failureRate) {
      throw http.ClientException('Failed to fetch');
    }
    return QuestionTranslation(
      question: 'Translation of the question for the monkey test',
      explanation: 'Translation of the explanation for the monkey test',
      subquestions: [
        for (final _ in question.subquestions) 'Translation of a part',
      ],
    );
  }
}

/// The first [perSet] questions of each practice set, so that a test reaches
/// the end of a set in a few steps.
List<QuestionBank> shortenBanks(List<QuestionBank> banks, {int perSet = 4}) {
  return [
    for (final bank in banks)
      () {
        final counts = <String, int>{};
        return QuestionBank(
          id: bank.id,
          title: bank.title,
          subtitle: bank.subtitle,
          mode: bank.mode,
          stage: bank.stage,
          hasChapters: bank.hasChapters,
          questions: [
            for (final question in bank.questions)
              if (counts.update(
                    '${question.workbookDisplayNo}|${question.chapterNumbers.firstOrNull}|${question.rangeStep}|${question.subquestions.isEmpty}',
                    (count) => count + 1,
                    ifAbsent: () => 1,
                  ) <=
                  perSet)
                question,
          ],
        );
      }(),
  ];
}
