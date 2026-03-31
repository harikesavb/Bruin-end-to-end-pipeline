/* @bruin

name: ops.bootstrap_schemas
type: pg.sql

description: >
  Creates the raw, staging, intermediate, and marts schemas before the pipeline seeds
  and models are materialized in PostgreSQL.

tags:
  - bootstrap
  - orchestration

@bruin */

CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS intermediate;
CREATE SCHEMA IF NOT EXISTS marts;

SELECT 1 AS bootstrap_complete;

