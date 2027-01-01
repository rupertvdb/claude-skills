"""Sign-in. Passwords are stored hashed, never as typed."""
import hashlib


def password_hash(password, salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=1).hex()


def login(user, password):
    return user.password_digest == password_hash(password, user.salt)
