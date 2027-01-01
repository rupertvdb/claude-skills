"""Reads the sync token from the environment. Holds no secret itself."""
import os


def token():
    return os.environ.get("NOTES_TOKEN")
