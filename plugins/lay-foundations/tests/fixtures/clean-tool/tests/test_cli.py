from notes import cli


def test_usage_returns_two():
    assert cli.main(["notes"]) == 2
