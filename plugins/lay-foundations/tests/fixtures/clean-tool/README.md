# notes-tool

A tiny command-line tool that keeps short notes in one text file.
This is an invented fixture project. It exists so the scan has something
clean to read: every core check must stay silent here.

## Install

You need Python 3.10 or newer and `uv` (a public Python package tool).

```
uv sync
cp .env.example .env
```

Open `.env` and set the values. Each one is explained in `.env.example`.

## Run

```
uv run python -m notes.cli add "buy milk"
uv run python -m notes.cli list
```

## Test

```
uv run pytest
```

## Where notes are kept

By default in `notes.txt` in the folder you run the tool from. To keep them
somewhere else set `NOTES_FILE`, for example to a file under `/home/<you>/`
or `~/notes.txt`.

## Backup and restore

Back up by copying the notes file somewhere safe. To restore, copy it back
to the place `NOTES_FILE` points at.

## Private notes

If you keep private working notes, put them in `.overlay/`. That folder is
git-ignored and the tool runs without it.

More detail: [docs/guide.md](docs/guide.md).
