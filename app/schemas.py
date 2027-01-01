from pydantic import BaseModel, Field

Paise = Field(gt=0, le=10_000_000, strict=True)     # max Rs 1,00,000 per transfer


class Register(BaseModel):
    email: str = Field(min_length=5, max_length=200, pattern=r"^[^@\s]+@[^@\s]+$")
    full_name: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=8, max_length=128)


class Login(BaseModel):
    email: str
    password: str


class TopUp(BaseModel):
    wallet_id: int
    amount_paise: int = Paise


class Payment(BaseModel):
    merchant_id: int
    amount_paise: int = Paise


class Refund(BaseModel):
    payment_id: int
    amount_paise: int = Paise
