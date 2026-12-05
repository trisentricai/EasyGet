FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential libpq-dev \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir -r requirements.txt

COPY . .

# Collect static at build time (optional). If it fails without env, remove this.
# RUN python manage.py collectstatic --noinput

EXPOSE 8000

# Use PORT env if provided (Voroa/platforms often set PORT).
# Run migrations in the background so gunicorn binds $PORT immediately for health checks.
CMD ["sh", "-c", "python manage.py migrate --noinput & exec gunicorn config.wsgi:application --bind 0.0.0.0:${PORT:-8000}"]