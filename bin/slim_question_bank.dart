/// Flutter asset transformer that shrinks a question bank JSON for release.
///
/// The files in `scraped/` keep everything the scraper recorded. The app reads
/// only part of it, so this runs at build time (see `transformers` in
/// pubspec.yaml) and drops the rest. The files in `scraped/` do not change.
library;

import 'dart:convert';
import 'dart:io';

/// Scraper bookkeeping that the app never reads. This is a list of what to
/// remove, not of what to keep, so a field added to the banks later still
/// reaches the app.
const _unusedQuestionFields = {
  'answer_delay_seconds',
  'asset_codes',
  'curriculum_ids',
  'explanation_image_urls',
  'explanation_url',
  'first_seen_run',
  'image_urls',
  'is_submitted_answer_correct',
  'matched_by',
  'movie_url',
  'nationwide_accuracy_label',
  'occurrences',
  'q_no_text',
  'question_image_urls',
  'question_url',
  'reference_url',
  'result_derived_answer',
  'result_status',
  'result_status_matches_explanation',
  'run_index',
  'school_accuracy_label',
  'seen_in',
  'seen_in_previous_banks',
  'similar_url',
  'sound_urls',
  'submitted_answer',
  'submitted_correct',
  'submitted_form_value',
  'textbook_refs',
};

/// `<rb>` tags and `<rp>` parentheses only matter to browsers without ruby
/// support. RubyText ignores both.
final _redundantRubyMarkup = RegExp(r'</?rb>|<rp>[^<]*</rp>');

void main(List<String> arguments) {
  final input = _option(arguments, 'input');
  final output = _option(arguments, 'output');
  final bank = jsonDecode(File(input).readAsStringSync());
  File(output).writeAsStringSync(jsonEncode(slimQuestionBank(bank as Map)));
}

String _option(List<String> arguments, String name) {
  final prefix = '--$name=';
  return arguments
      .firstWhere((argument) => argument.startsWith(prefix))
      .substring(prefix.length);
}

Map<Object?, Object?> slimQuestionBank(Map<Object?, Object?> bank) {
  return {
    for (final entry in bank.entries)
      entry.key: entry.key == 'questions'
          ? [
              for (final question in entry.value as List)
                _slimQuestion(question as Map),
            ]
          : entry.value,
  };
}

Map<Object?, Object?> _slimQuestion(Map<Object?, Object?> question) {
  return {
    for (final entry in question.entries)
      if (!_unusedQuestionFields.contains(entry.key) && !_isEmpty(entry.value))
        entry.key: _slimValue(entry.key, entry.value),
  };
}

bool _isEmpty(Object? value) =>
    value == null || value == '' || value is List && value.isEmpty;

Object? _slimValue(Object? key, Object? value) {
  if (value is String && key is String && key.endsWith('ruby_html')) {
    return value.replaceAll(_redundantRubyMarkup, '');
  }
  if (key == 'subquestions' && value is List) {
    return [
      for (final subquestion in value)
        subquestion is Map ? _slimQuestion(subquestion) : subquestion,
    ];
  }
  return value;
}
