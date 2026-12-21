"""Russian past-tense verbs that agree with a person's gender: «добавил», «добавила», «добавил(а)»."""

from typing import Literal

Gender = Literal["male", "female"]


def past(verb: str, gender: str | None) -> str:
    """``verb`` is the masculine past form («взял»): -а for women, «(а)» when the gender isn't set."""
    if gender == "male":
        return verb
    if gender == "female":
        return verb + "а"
    return verb + "(а)"
