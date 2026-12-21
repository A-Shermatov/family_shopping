import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/utils/grammar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('past tense follows the gender, neutral when it is not set', () {
    expect(pastVerb('добавил', 'male'), 'добавил');
    expect(pastVerb('добавил', 'female'), 'добавила');
    expect(pastVerb('добавил', null), 'добавил(а)');
  });

  test('a person: by their gender, «Вы» in the plural, older data without gender stays neutral', () {
    Person p(String name, String? gender) =>
        Person.fromJson({'id': 1, 'display_name': name, 'name': name, if (gender != null) 'gender': gender});
    expect(p('Мама', 'female').past('взял'), 'взяла');
    expect(p('Папа', 'male').past('Взял'), 'Взял');
    expect(p('Сын', null).past('купил'), 'купил(а)');
    expect(p('Вы', 'male').past('добавил'), 'добавили');
  });
}
