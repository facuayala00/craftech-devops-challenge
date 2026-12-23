#!/bin/sh
set -eu

if [ -n "${SQL_HOST:-}" ]; then
    python - <<'PY'
import os
import socket
import time

address = (os.environ["SQL_HOST"], int(os.getenv("SQL_PORT", "5432")))
for attempt in range(30):
    try:
        with socket.create_connection(address, timeout=2):
            break
    except OSError:
        if attempt == 29:
            raise
        time.sleep(1)
PY
fi

if [ "${RUN_MIGRATIONS:-true}" = true ]; then
    python manage.py migrate --noinput
    python manage.py shell <<'PY'
from django.contrib.auth import get_user_model
from django.core.management import call_command
from django.core.management.color import no_style
from django.db import connection, transaction

User = get_user_model()
with transaction.atomic():
    if not User.objects.exists():
        call_command("loaddata", "initial_data.json")
        with connection.cursor() as cursor:
            for sql in connection.ops.sequence_reset_sql(no_style(), [User]):
                cursor.execute(sql)
        print("User sequence synchronized")
    else:
        print("Users already exist, skipping fixture")
PY
fi

exec "$@"
