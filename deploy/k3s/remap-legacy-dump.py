"""Map a plain pg_dump of the old TRPG Chat public schema to trpg_chat."""

import sys


in_copy = False
for line in sys.stdin:
    statement = line.rstrip("\r\n")
    if in_copy:
        sys.stdout.write(line)
        if statement == r"\.":
            in_copy = False
        continue
    if statement == "CREATE SCHEMA public;":
        continue

    sys.stdout.write(line.replace("public.", "trpg_chat."))
    in_copy = statement.startswith("COPY ") and statement.endswith(" FROM stdin;")

if in_copy:
    raise SystemExit("The PostgreSQL dump ended inside a COPY block.")
