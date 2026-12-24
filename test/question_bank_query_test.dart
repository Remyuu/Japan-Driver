import 'package:flutter_test/flutter_test.dart';
import 'package:japan_driver/models/question_bank.dart';

QuestionBankSummary _summary(
  String id,
  List<String> questionIds, {
  List<RangeStepSummary> rangeSteps = const [],
}) {
  return QuestionBankSummary(
    id: id,
    title: id,
    subtitle: '',
    hasChapters: false,
    questionIds: questionIds,
    workbooks: const [],
    chapters: const [],
    rangeSteps: rangeSteps,
  );
}

void main() {
  final summaries = [
    _summary('karimen_1to1', ['a', 'b']),
    _summary('sotsuken_1to1', ['b', 'c']),
    _summary('curriculum_stage1', ['a', 'c', 'd']),
    _summary(
      'difficult',
      ['b', 'e', 'f'],
      rangeSteps: const [
        RangeStepSummary(step: 1, questionIds: ['b', 'e']),
        RangeStepSummary(step: 2, questionIds: ['f']),
      ],
    ),
  ];

  test('picks the first bank that has each question', () {
    expect(const QuestionBankQuery(questionIds: {}).bankIds(summaries), []);
    expect(
      const QuestionBankQuery(questionIds: {'a', 'b'}).bankIds(summaries),
      ['karimen_1to1'],
    );
    expect(
      const QuestionBankQuery(questionIds: {'a', 'c', 'x'}).bankIds(summaries),
      ['karimen_1to1', 'sotsuken_1to1'],
    );
  });

  test('searches the preferred bank first', () {
    expect(
      const QuestionBankQuery(
        questionIds: {'a', 'c', 'e'},
        preferredBankId: 'curriculum_stage1',
      ).bankIds(summaries),
      ['curriculum_stage1', 'difficult'],
    );
  });

  test('stays within one stage', () {
    expect(
      const QuestionBankQuery(
        questionIds: {'c', 'e', 'f'},
        stageId: 'karimen',
      ).bankIds(summaries),
      ['curriculum_stage1', 'difficult'],
    );
    expect(
      const QuestionBankQuery(
        questionIds: {'e'},
        stageId: 'sotsuken',
      ).bankIds(summaries),
      [],
    );
  });

  test('equal queries share one provider', () {
    const query = QuestionBankQuery(questionIds: {'a', 'b'}, stageId: 's');

    expect(QuestionBankQuery(questionIds: {'b', 'a'}, stageId: 's'), query);
    expect(
      QuestionBankQuery(questionIds: {'b', 'a'}, stageId: 's').hashCode,
      query.hashCode,
    );
    expect(QuestionBankQuery(questionIds: {'a'}, stageId: 's'), isNot(query));
  });
}
