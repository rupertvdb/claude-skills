"""The one module that talks to the payments provider."""
import os

import stripe


def charge(org_id, amount_pence):
    stripe.api_key = os.environ["PAYMENTS_KEY"]
    return stripe.PaymentIntent.create(amount=amount_pence, currency="gbp", metadata={"org_id": str(org_id)})
