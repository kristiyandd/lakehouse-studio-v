FROM python:3.13-slim-trixie
RUN apt-get update && apt-get install -y --no-install-recommends openjdk-21-jre-headless procps \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /lakehouse
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY handoff handoff
RUN python -c "from handoff.session import spark; spark().stop()"
CMD ["python", "-m", "handoff", "run", "/lake"]
