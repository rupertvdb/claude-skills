"""Report routes."""
from openai import OpenAI

SUMMARY_API = "https://api.openai.com/v1/chat/completions"


def summary(user, rows):
    if not user.is_admin:
        return None
    client = OpenAI()
    return client.chat.completions.create(model="any", messages=[{"role": "user", "content": str(rows)}])
