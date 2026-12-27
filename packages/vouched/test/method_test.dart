import 'dart:convert';

import 'package:test/test.dart';
import 'package:vouched/vouched.dart';

void main() {
  test('a method with neither source nor choice is refused', () {
    expect(() => Method('x', meaning: 'A sum.'), throwsArgumentError);
    expect(
      () => Method('x', meaning: 'A sum.', source: ' '),
      throwsArgumentError,
    );
    expect(() => Method('', meaning: 'A', choice: 'b'), throwsArgumentError);
    expect(Method('x', meaning: 'A sum.', choice: 'Ours.').key, 'x');
  });

  test('every method of the package has a key of its own', () {
    expect({for (final m in methods) m.key}, hasLength(methods.length));
    expect(jsonDecode(jsonEncode(methods)), hasLength(methods.length));
    expect(methods.clear, throwsUnsupportedError);
  });
}
