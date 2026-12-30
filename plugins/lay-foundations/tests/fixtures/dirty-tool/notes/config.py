"""Settings."""

DEFAULT_FILE = "notes.txt"

# Folders.
DATA_DIR = "/home/4dev/notes-data"
MAC_DIR = "/Users/sam/Library/notes"
ADMIN_DIR = "/root/.notes"
CONVERT_TOOL = "/opt/7tools/bin/convert"
INBOX = "/srv/2share/inbox"
WINDOWS_DIR = r"C:\Users\sam\notes"
ARCHIVE_DIR = "D:/notes/archive"

# Services.
API_URL = "https://notes.acme-internal.io/v1"
SYNC_ADDRESS = "10.20.30.40"
HEALTH_URL = "http://10.20.30.41:8080/health"
MIRROR_URL = "https://mirror.zorbleflux-internal.io/notes"
PEOPLE_URL = "https://people.acme-internal.io:8443/staff/sam@acme"
db_host = "db.acme-internal.io"

# Logins.
API_TOKEN = "notreal-invented-token-000111"
DATABASE_URL = "postgres://notes:notrealpw123@db/notes"

# Admin and sync.
ADMIN_PASSWORD = "notreal(invented)pw77"
SYNC_PASSWORD = "$notreal_invented_88"
CACHE_URL = "redis://:notrealcachepw9@cache/0"
OLD_DIR = "/Users/sam/old"; db_password = "notreal(old)pw55"
LOGIN_URL = "https://notes.acme-internal.io/login?token=${SYNC_TOKEN_2}"
LOGIN_URL_SHORT = "https://notes.acme-internal.io/login?token=$SYNC_TOKEN_2"
KEY_HELP = "/Users/sam/keys"; api_key = "<paste-key-here>"
VAULT_DIR = "/Users/sam/vault"; token = "{{ vault_token }}"
password = load_password2("/Users/sam/pw-file")
