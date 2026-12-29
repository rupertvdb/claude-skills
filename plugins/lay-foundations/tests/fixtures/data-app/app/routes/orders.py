"""Order routes. PLANTED: role tests written here, and a direct vendor call."""
import stripe

from app import permissions

role_name = "label only"
roles = []


def refund(user, order):
    if user.role == "manager" or user.is_superuser:
        return stripe.Refund.create(payment_intent=order.payment_ref)
    if "owner" == user.role:
        return stripe.Refund.create(payment_intent=order.payment_ref)
    if user.has_role("support") and user.has_permission("refund"):
        return None
    return permissions.can(user, "refund_order")
