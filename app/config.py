import os

DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://campus_api:dev_only_password@localhost:5432/campusledger")
JWT_SECRET = os.environ["JWT_SECRET"]          # no default on purpose
TOKEN_MINUTES = 60
