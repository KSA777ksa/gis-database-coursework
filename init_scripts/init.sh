#!/bin/bash
# ============================================================================
# GIS DATABASE INITIALIZATION
# Runs automatically ONCE on the first container start (when the volume is empty).
# Executes all SQL scripts in the correct order.
# ============================================================================
set -e

# Set session timezone: aligned with ALTER DATABASE in 00_database_settings.sql
# to ensure timestamptz values are generated in the fields' timezone.
export PGTZ="Asia/Yekaterinburg"

run_sql() {
    echo ""
    echo "============================================================"
    echo ">>> Executing: $1"
    echo "============================================================"
    psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f "$1"
}

run_sql /init/ddl/00_database_settings.sql
run_sql /init/ddl/01_schema_tables.sql
run_sql /init/data/02_seed_reference.sql
run_sql /init/data/03_generate_events.sql
run_sql /init/data/04_operational_tail.sql
run_sql /init/ddl/06_indexes.sql
run_sql /init/ddl/11_function.sql
run_sql /init/mart/13_mart_ddl.sql
run_sql /init/mart/14_mart_populate.sql
run_sql /init/data/05_quality_checks.sql

echo ""
echo "============================================================"
echo "=== GIS DATABASE INITIALIZATION COMPLETED SUCCESSFULLY ==="
echo "============================================================"