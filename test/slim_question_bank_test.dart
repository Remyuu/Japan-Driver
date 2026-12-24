import 'package:flutter_test/flutter_test.dart';
import 'package:japan_driver/widgets/ruby_text.dart';

import '../bin/slim_question_bank.dart';

void main() {
  test('drops scraper fields and empty values, keeps the rest', () {
    final slim = slimQuestionBank({
      'source': {'mode': '一問一答形式'},
      'questions': [
        {
          'question_key': 'q1',
          'question': '問題',
          'question_zh': '题目',
          'a_field_added_later': 1,
          'sound_urls': ['https://example.com/a.mp3'],
          'occurrences': [1, 2],
          'question_image_paths': <String>[],
          'explanation': '',
          'subquestions': [
            {'text': '小問', 'answer': '○', 'text_zh': '小题', 'ruby_html': null},
          ],
        },
      ],
    });

    expect(slim, {
      'source': {'mode': '一問一答形式'},
      'questions': [
        {
          'question_key': 'q1',
          'question': '問題',
          'question_zh': '题目',
          'a_field_added_later': 1,
          'subquestions': [
            {'text': '小問', 'answer': '○', 'text_zh': '小题'},
          ],
        },
      ],
    });
  });

  test('shorter ruby markup parses to the same segments', () {
    const source =
        '<ruby><rb>黄色</rb><rp>(</rp><rt>きいろ</rt><rp>)</rp></ruby>の'
        '<ruby><rb>信号</rb><rp>(</rp><rt>しんごう</rt><rp>)</rp></ruby>（図）';
    final slim = slimQuestionBank({
      'questions': [
        {'question_ruby_html': source},
      ],
    });
    final slimSource =
        ((slim['questions']! as List).single as Map)['question_ruby_html']
            as String;

    expect(
      slimSource,
      '<ruby>黄色<rt>きいろ</rt></ruby>の<ruby>信号<rt>しんごう</rt></ruby>（図）',
    );
    List<(String, String?)> segments(String html) => [
      for (final segment in parseRubySegments(html, ''))
        (segment.text, segment.ruby),
    ];
    expect(segments(slimSource), segments(source));
  });
}
