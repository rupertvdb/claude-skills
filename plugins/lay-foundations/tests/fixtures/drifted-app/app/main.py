"""bookings-app: lists rooms."""
import os


def database_url():
    return os.environ["DATABASE_URL"]


if __name__ == "__main__":
    print("rooms are listed from", "the database named in DATABASE_URL")
