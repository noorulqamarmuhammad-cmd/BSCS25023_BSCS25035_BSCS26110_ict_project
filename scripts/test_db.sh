#!/usr/bin/env bash
# Runs migrations + seed + the end-to-end database test on a scratch local PostgreSQL DB.
# Usage: PGHOST=localhost PGUSER=postgres ./scripts/test_db.sh      (needs psql)
set -euo pipefail
cd "$(dirname "$0")/.."
DB=linkora_test
psql -v ON_ERROR_STOP=1 -q -d postgres -c "drop database if exists $DB" -c "create database $DB"
for f in supabase/tests/00_local_shim.sql supabase/migrations/00*.sql supabase/seed.sql supabase/tests/01_flow_test.sql supabase/tests/02_chat_test.sql; do
  echo ">> $f"; psql -v ON_ERROR_STOP=1 -q -d $DB -f "$f"
done
echo "ALL DATABASE TESTS PASSED"
