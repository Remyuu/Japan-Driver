import 'package:flutter_test/flutter_test.dart';
import 'package:japan_driver/models/question_bank.dart';
import 'package:japan_driver/repositories/question_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';
import 'support/monkey.dart';

/// To search more: `flutter test test/monkey_test.dart --dart-define=MONKEY_SEEDS=200`.
/// To repeat one run, set `MONKEY_FIRST_SEED` to its seed and `MONKEY_SEEDS` to 1.
const _seedCount = int.fromEnvironment('MONKEY_SEEDS', defaultValue: 8);
const _firstSeed = int.fromEnvironment('MONKEY_FIRST_SEED', defaultValue: 1);
const _stepCount = int.fromEnvironment('MONKEY_STEPS', defaultValue: 120);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<QuestionBank> fullBanks;
  late List<QuestionBank> shortBanks;

  setUpAll(() async {
    fullBanks = await const QuestionRepository().loadBanks();
    shortBanks = shortenBanks(fullBanks);
  });

  for (var seed = _firstSeed; seed < _firstSeed + _seedCount; seed += 1) {
    testWidgets('random use finds no problems, seed $seed', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final monkey = Monkey(
        tester,
        seed: seed,
        banks: seed % 4 == 0 ? fullBanks : shortBanks,
      );
      await monkey.run(stepCount: _stepCount);
      expect(monkey.problems, isEmpty, reason: monkey.problems.join('\n'));
    });
  }
}
