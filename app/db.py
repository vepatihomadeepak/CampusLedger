from contextlib import contextmanager

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from . import config

pool = ConnectionPool(config.DATABASE_URL, min_size=1, max_size=10,
                      kwargs={"row_factory": dict_row}, open=False)


@contextmanager
def transaction(user_id=None):
    """One request = one transaction. The user id is local to it, so it
    can never leak to the next request that reuses the connection."""
    with pool.connection() as conn, conn.transaction():
        if user_id is not None:
            conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id),))
        yield conn
