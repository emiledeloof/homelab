-- Idempotent: safe to run on every deploy. Expects psql var :grafana_password
\set ON_ERROR_STOP on

-- Read-only role for Grafana
SELECT format('CREATE ROLE grafana LOGIN PASSWORD %L', :'grafana_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'grafana') \gexec
SELECT format('ALTER ROLE grafana PASSWORD %L', :'grafana_password') \gexec
GRANT CONNECT ON DATABASE telemetry TO grafana;
GRANT USAGE ON SCHEMA public TO grafana;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO grafana;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO grafana;

-- Compression (segment by aircraft) and retention
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM timescaledb_information.hypertables
                 WHERE hypertable_name = 'aircraft_positions' AND compression_enabled) THEN
    ALTER TABLE aircraft_positions SET (
      timescaledb.compress,
      timescaledb.compress_segmentby = 'icao',
      timescaledb.compress_orderby = 'time DESC');
  END IF;
END $$;
SELECT add_compression_policy('aircraft_positions', INTERVAL '2 days', if_not_exists => true);
SELECT add_retention_policy('aircraft_positions', INTERVAL '90 days', if_not_exists => true);
