import 'package:flutter_test/flutter_test.dart';
import 'package:linkora/core/strings.dart';
import 'package:linkora/core/constants.dart';

void main() {
  test('every category has an English label, an icon and suggested questions', () {
    for (final k in categoryList) {
      expect(catLabel(k), isNotEmpty);
      expect(categoryIcons.containsKey(k), isTrue);
      expect(suggestedQuestions.containsKey(k), isTrue);
    }
  });
  test('translations fall back to English then to the key', () {
    expect(tr('i_found'), 'I FOUND SOMETHING');
    expect(tr('no_such_key'), 'no_such_key');
  });
  test('phone regex accepts Pakistani mobile numbers', () {
    expect(phoneRegex.hasMatch('03001234567'), isTrue);
    expect(phoneRegex.hasMatch('+923001234567'), isTrue);
    expect(phoneRegex.hasMatch('0421234567'), isFalse);
  });
}
