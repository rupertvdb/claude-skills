"""The one place that decides who may do what. Routes call can()."""

RULES = {
    "refund_order": ("owner", "manager"),
    "read_report": ("owner", "manager", "staff"),
}


def can(user, action):
    if user.role == "owner":
        return True
    if user.is_admin:
        return True
    return user.role in RULES.get(action, ())
