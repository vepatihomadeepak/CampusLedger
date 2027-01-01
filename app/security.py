from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from . import config

hasher = PasswordHasher()
bearer = HTTPBearer()


def check_password(stored_hash, password):
    try:
        return hasher.verify(stored_hash, password)
    except VerifyMismatchError:
        return False


def make_token(user_id):
    expires = datetime.now(timezone.utc) + timedelta(minutes=config.TOKEN_MINUTES)
    return jwt.encode({"sub": str(user_id), "exp": expires}, config.JWT_SECRET, "HS256")


def current_user(cred: HTTPAuthorizationCredentials = Depends(bearer)) -> int:
    try:
        data = jwt.decode(cred.credentials, config.JWT_SECRET, algorithms=["HS256"])
        return int(data["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        raise HTTPException(401, "invalid or expired token")
