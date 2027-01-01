from app import permissions


class User:
    role = "owner"
    is_admin = False


def test_owner_can_refund():
    assert permissions.can(User(), "refund_order")
