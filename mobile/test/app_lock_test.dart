import 'package:family_shopping/features/lock/app_lock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('secret hashing is salted and repeatable', () {
    const salt = 'AAECAwQFBgcICQoLDA0ODw==';
    final a = hashSecret('1234', salt, iterations: 1000);
    expect(hashSecret('1234', salt, iterations: 1000), a);
    expect(hashSecret('1235', salt, iterations: 1000), isNot(a));
    expect(hashSecret('1234', 'DwAAAAAAAAAAAAAAAAAAAA==', iterations: 1000), isNot(a));
  });

  test('a pause only after several wrong tries, growing', () {
    expect(lockPenalty(4), Duration.zero);
    expect(lockPenalty(5), const Duration(seconds: 30));
    expect(lockPenalty(6), const Duration(minutes: 1));
    expect(lockPenalty(20), const Duration(minutes: 10));
  });
}
