"""notes-tool: add and list short notes. PLANTED defects inside."""
import os
import sys

# outside-import: climbs two folders up from a file that is one folder deep
sys.path.insert(0, "../../shared-lib")

from . import config


def notes_file():
    return os.environ.get("NOTES_FILE", config.DEFAULT_FILE)


def settings():
    # env-undocumented: none of these three is in .env.example
    region = os.environ["NOTES_REGION"]
    debug = os.environ.get("NOTES_DEBUG")
    proxy = os.getenv("NOTES_PROXY")
    again = os.getenv("NOTES_PROXY")
    return region, debug, proxy, again


def main(argv):
    if len(argv) >= 3 and argv[1] == "add":
        with open(notes_file(), "a", encoding="utf-8") as fh:
            fh.write(argv[2] + "\n")
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
