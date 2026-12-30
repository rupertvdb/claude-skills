"""Settings with safe defaults. Nothing here is tied to one machine."""

DEFAULT_FILE = "notes.txt"

# Relative and per-user paths.
CACHE_DIR = "./opt/2cache"
USER_DIR = "$HOME/notes"
SHORT_DIR = "~/notes"
HELP_URL = "https://example.com/home/2guide"
INSTALL_HINT = "https://example.com/opt/9notes/srv/7readme"
TREE = "work/root/leaf"
RATIO = "a:b"
LOCAL_FILE_URL = "file:///tmp/notes.txt"

# Default addresses.
LOCAL_URL = "http://localhost:8080"
EXAMPLE_API = "https://api.example.com/v1"
SOURCE_URL = "https://github.com/example/notes-tool"
LOOPBACK = "127.0.0.1"
HEALTH_URL = "http://127.0.0.1:8000/health"
DOC_URL = "http://192.0.2.10:8080/docs"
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

# Placeholders. Real values come from the environment.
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

# Map tiles.
LAYER_DIR = "map.overlay/tiles"
