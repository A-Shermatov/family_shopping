/// Russian past-tense verbs that agree with a person's gender: «добавил», «добавила», «добавил(а)».
///
/// [verb] is the masculine form («Взял», «купил»). Gender is 'male', 'female' or null (not set).
String pastVerb(String verb, String? gender) => switch (gender) {
      'male' => verb,
      'female' => '${verb}а',
      _ => '${verb}(а)',
    };

/// Gender choices for the profile; null means «Не указан».
const genderOptions = <(String?, String)>[(null, 'Не указан'), ('male', 'Мужской'), ('female', 'Женский')];
