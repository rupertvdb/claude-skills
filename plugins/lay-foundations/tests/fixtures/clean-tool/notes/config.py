"""Settings with safe defaults. Nothing here is tied to one machine."""

DEFAULT_FILE = "notes.txt"

# Paths that look a little like machine paths but are not. (Folder names
# start with a digit on purpose, so they read as made up.)
CACHE_DIR = "./opt/2cache"
USER_DIR = "$HOME/notes"
SHORT_DIR = "~/notes"
HELP_URL = "https://example.com/home/2guide"
INSTALL_HINT = "https://example.com/opt/9notes/srv/7readme"
TREE = "work/root/leaf"
RATIO = "a:b"
LOCAL_FILE_URL = "file:///tmp/notes.txt"

# Hosts and addresses that are fine to ship.
LOCAL_URL = "http://localhost:8080"
EXAMPLE_API = "https://api.example.com/v1"
SOURCE_URL = "https://github.com/example/notes-tool"
LOOPBACK = "127.0.0.1"
ANY_ADDRESS = "0.0.0.0"
DOC_ADDRESS = "192.0.2.10"
NETMASK = "255.255.255.0"
VERSION = "1.2.3"
host = "localhost"
server_file = "main.py"
db_host = "db"
COMPOSE_URL = "http://db:5432"
PORT_URL = "https://localhost:8443/path"
MAIL_LINK = "https://example.com:8443/people/a@b"

# Secret-like names with no secret in them.
password = "change-me-please-now"
api_key = "<paste your key here>"
token_hint = "short"
DATABASE_URL = "postgres://notes:${DB_PASSWORD}@db/notes"
PREFIX_ONLY = "sk-short"
TEAM = "task-force-for-notes-and-other-things"
KEY_ID_STUB = "AKIA1234"
stripes = 3
secret_key = "your-secret-key-goes-here"
token_template = "{{ vault_token_value }}"
api_key_mask = "xxxxxxxxxxxxxxxx"
password_shown = "************"

# Not the private overlay folder.
LAYER_DIR = "map.overlay/tiles"
