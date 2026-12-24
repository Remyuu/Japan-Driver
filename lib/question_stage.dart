import 'models/question_bank.dart';

String? questionStageId(DriverQuestion question) {
  return stageIdForQuestion(
    bankId: question.bankId,
    rangeStep: question.rangeStep,
  );
}

String? stageIdForQuestion({required String bankId, required int? rangeStep}) {
  return switch (bankId) {
    'karimen_1to1' || 'karimen_test' || 'curriculum_stage1' => 'karimen',
    'sotsuken_1to1' || 'sotsuken_test' || 'curriculum_stage2' => 'sotsuken',
    'difficult' => switch (rangeStep) {
      1 => 'karimen',
      2 => 'sotsuken',
      _ => null,
    },
    _ => null,
  };
}
