from app import main


def test_module_loads():
    assert callable(main.database_url)
