# notes-tool (the dirty copy)

The same tiny notes tool as the clean fixture, with one planted defect for
each core check. Everything here is invented. The "secrets" are made-up
strings that open nothing.

## Install

```
pip install -e .
make bootstrap
```

Then ask the team for the shared settings file and put it next to the tool.

## Run

```
python -m notes.cli add "buy milk"
```

The project was first written for the zorbleflux team.
