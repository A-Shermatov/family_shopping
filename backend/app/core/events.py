"""In-process domain events.

Modules never call each other's repositories. When a module needs to react to
something that happened in another module (a member was removed, items were
claimed...), the source module publishes an event and the interested module
subscribes to it. Handlers run synchronously inside the publisher's
transaction, using the same connection, so everything commits or rolls back
together.
"""

from collections import defaultdict
from collections.abc import Awaitable, Callable
from typing import Any

import aiomysql

Handler = Callable[..., Awaitable[None]]

_handlers: dict[str, list[Handler]] = defaultdict(list)

# Event names (kept here so publishers and subscribers share one spelling).
MEMBER_REMOVED = "circles.member_removed"  # circle_id, user_id, reason: left|removed|blocked
JOIN_REQUESTED = "circles.join_requested"  # circle_id, request_id, user_id
JOIN_DECIDED = "circles.join_decided"  # circle_id, user_id, approved
ITEMS_CREATED = "items.created"  # circle_id, item_ids, user_id, urgent
ITEMS_CLAIMED = "items.claimed"  # circle_id, item_ids, user_id
LIST_SEEN = "items.list_seen"  # circle_id, user_id, since, until (the person looked at the shared list)
PURCHASE_COMPLETED = "expenses.purchase_completed"  # circle_id, expense_id, user_id, item_ids, returned_ids
EXPENSE_ADDED = "expenses.added"  # circle_id, expense_id, user_id, amount (checkout or standalone)


def subscribe(event: str) -> Callable[[Handler], Handler]:
    def decorator(func: Handler) -> Handler:
        _handlers[event].append(func)
        return func

    return decorator


async def publish(conn: aiomysql.Connection, event: str, **payload: Any) -> None:
    for handler in _handlers.get(event, []):
        await handler(conn, **payload)
