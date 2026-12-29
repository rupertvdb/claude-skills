"""Settings. PLANTED defects: every value below is tied to one machine or
one private network. All names, paths and addresses are invented. The folder
names start with a digit on purpose, so they read as made up."""

DEFAULT_FILE = "notes.txt"

# hard-path
DATA_DIR = "/home/4dev/notes-data"
MAC_DIR = "/Users/sam/Library/notes"
ADMIN_DIR = "/root/.notes"
CONVERT_TOOL = "/opt/7tools/bin/convert"
INBOX = "/srv/2share/inbox"
WINDOWS_DIR = r"C:\Users\sam\notes"
ARCHIVE_DIR = "D:/notes/archive"

# hard-host
API_URL = "https://notes.acme-internal.io/v1"
SYNC_ADDRESS = "10.20.30.40"
db_host = "db.acme-internal.io"

# secret-shape (invented values, not real key formats)
API_TOKEN = "notreal-invented-token-000111"
DATABASE_URL = "postgres://notes:notrealpw123@db/notes"

# Masking. Every literal below is invented. The first group must be hidden in
# the scan output; the placeholders and the function call must stay readable.
ADMIN_PASSWORD = "notreal(invented)pw77"
SYNC_PASSWORD = "$notreal_invented_88"
CACHE_URL = "redis://:notrealcachepw9@cache/0"
OLD_DIR = "/Users/sam/old"; db_password = "notreal(old)pw55"
LOGIN_URL = "https://notes.acme-internal.io/login?token=${SYNC_TOKEN_2}"
LOGIN_URL_SHORT = "https://notes.acme-internal.io/login?token=$SYNC_TOKEN_2"
KEY_HELP = "/Users/sam/keys"; api_key = "<paste-key-here>"
VAULT_DIR = "/Users/sam/vault"; token = "{{ vault_token }}"
password = load_password2("/Users/sam/pw-file")
