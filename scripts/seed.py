"""Creates an admin and two shops for local testing. Run as the database owner."""
import os

import psycopg
from argon2 import PasswordHasher

hasher = PasswordHasher()
password = os.environ.get("SEED_PASSWORD", "change-me-123")

with psycopg.connect(os.environ["ADMIN_URL"]) as db:
    for email, name, role in [("admin@campus.test", "Admin", "admin"),
                              ("canteen@campus.test", "Main Canteen", "merchant"),
                              ("print@campus.test", "Print Shop", "merchant")]:
        row = db.execute(
            "INSERT INTO users (email, full_name, password_hash, role) VALUES (%s,%s,%s,%s) "
            "ON CONFLICT DO NOTHING RETURNING id",
            (email, name, hasher.hash(password), role)).fetchone()
        if row and role == "merchant":
            db.execute("INSERT INTO accounts (owner_id, kind, name) VALUES (%s,'merchant',%s)",
                       (row[0], name))
print("seeded; password:", password)
