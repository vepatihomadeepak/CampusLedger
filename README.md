# CampusLedger
A double-entry wallet for campus payments, built on PostgreSQL and FastAPI.

## Run it (Linux, macOS or WSL; needs Docker, Python 3.11+, psql)
    docker compose up -d --wait
    python -m venv .venv && source .venv/bin/activate
    pip install -r requirements.txt
    cp .env.example .env          # then edit JWT_SECRET
    set -a && source .env && set +a
    ./scripts/migrate.sh
    python scripts/seed.py
    python -m pytest -q
    uvicorn app.main:app --reload   # open http://localhost:8000/docs

To start over: docker compose down -v

Started from AI-generated starter code; my changes are tracked in the commit history.
