"""notes-tool: add and list short notes."""
import os
import sys

from . import config


def notes_file():
    return os.environ.get("NOTES_FILE", config.DEFAULT_FILE)


def sync_target():
    # Both are optional. With neither set the tool works offline.
    url = os.getenv("NOTES_API_URL")
    token = os.environ["NOTES_TOKEN"] if "NOTES_TOKEN" in os.environ else None
    return url, token


def main(argv):
    home = os.environ.get("HOME", "")
    if len(argv) >= 3 and argv[1] == "add":
        with open(notes_file(), "a", encoding="utf-8") as fh:
            fh.write(argv[2] + "\n")
        return 0
    if len(argv) >= 2 and argv[1] == "list":
        if os.path.exists(notes_file()):
            with open(notes_file(), encoding="utf-8") as fh:
                sys.stdout.write(fh.read())
        return 0
    sys.stderr.write("usage: notes add TEXT | notes list (home: %s)\n" % home)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
