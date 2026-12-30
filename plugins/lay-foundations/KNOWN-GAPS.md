# lay-foundations: known gaps

Things the scan (`skills/lay-foundations/scan.sh`) is known to miss or get
wrong, kept here as follow-ups. None of them makes the scan report a check as
clean when it could not run; each one is a case where a check runs and does
not see something.

## Checks that miss a form

| Check | What it misses |
|---|---|
| `outside-import` | A climb written as `./../..`, and a climb built in code, such as `join(__dirname, "..", "..")`. |
| `overlay` | A use of the overlay folder built in code, such as `os.path.join(".overlay", ...)`. |
| `env-undocumented` | Destructured reads (`const { NAME } = process.env`), and reads in Rust and C#. |
| `private-terms` | A private word in a file name. Only file contents are searched. A file name is also printed as it is in every finding, even when it holds a private word. |
| `secret-shape` | A password inside a URL when the password holds a slash. (It is still masked wherever the line is printed.) |
| Table checks | SQL written for MySQL or SQLite. Every tracked `.sql` file is read as Postgres, with no warning, and the results can be wrong both ways. |
| Table checks | `CREATE TABLE ... OF type` and other forms with no column list are reported as "could not be read" instead of being understood. |

## Masking

- Masking is text matching. A secret in a form the scan does not know is
  printed as it is. Known cases: an unquoted value after a secret-like name
  that reads as code (`password=abc.def`, `token=word(`) outside the secret
  check; a URL password that is all digits and is followed by a slash
  (`scheme://user:1234/x@host`); a `Basic` or `Bearer` value shorter than
  eight characters.
- Over-masking also happens: a URL with a port and an `@` later in its path
  can lose part of the path to `****`.

## Files

- Tracked symlinks are followed when the scan opens the example env file,
  the requirements file and CI workflows by name. (The SQL reader and the
  binary test skip symlinks.)
- A file name with a colon in it is split in the wrong place in the output.
- A text file that the project marks as binary and whose name holds a quote,
  backslash, tab or newline is not searched. It is counted in a
  `SKIPPED marked-binary-odd-names` line.
- Files with a newline or tab in the name are searched for text but are not
  seen by the checks that go by file name. They are counted in a
  `SKIPPED odd-file-names` line.

## The skill

- With more than 50 candidates in one check, only the first 50 are printed
  and judged. The skill says so in the report; it does not page through the
  rest.
- The reading steps (false-alarm check, paper walk, layer marks) are done by
  the model and have no automated test.

## Not tested

- macOS and BSD tools, and bash 3.2. The scripts avoid GNU-only options on
  purpose, and the tests pass with gawk, mawk and busybox awk on Linux, but
  nothing was run on another system.
- The real `detect-secrets` tool. The tests use a stand-in.
- Other secret scanners (for example `gitleaks`) are not supported.
