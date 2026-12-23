-- Creates the owner's read-only SQL access to the lakehouse in a local DuckDB file:
-- one schema per layer, a view per small table and a macro per large one. The file
-- holds only definitions; every query reads the tables from R2.
--
-- Input: the R2 key, registered beforehand as a DuckDB persistent secret, since
-- creating a view or a macro already opens its table.
-- Run from the project root; it can be repeated, and must be when a table is added
-- or its columns change:
--   duckdb -bail ~/lakehouse.duckdb < pipeline/scripts/create_lakehouse_access.sql

create schema if not exists gold;
create schema if not exists silver;
create schema if not exists control;

-- Large tables: the dates are required, so that no query reads a whole table by
-- mistake (s023 D4, Guards: macros with required dates for the large tables).
-- `between` on the partition column is the form that skips files. The parameters
-- have no type, since a `date` one would reject a date written as '2026-12-01'.

create or replace macro gold.fct_system_capture(first_date, last_date) as table
select *
from delta_scan('r2://bikesharing-lakehouse/gold/fct_system_capture')
where local_date between first_date and last_date;

-- By the day the episode started, the table's partition.
create or replace macro gold.fct_episode(first_date, last_date) as table
select *
from delta_scan('r2://bikesharing-lakehouse/gold/fct_episode')
where local_date between first_date and last_date;

create or replace macro silver.station_stock(first_date, last_date) as table
select *
from delta_scan('r2://bikesharing-lakehouse/silver/station_stock')
where local_date between first_date and last_date;

-- The parameters are not named `system` and `feed`: inside a macro, a parameter
-- hides the column of the same name, and the filter would always be true.
create or replace macro control.processed_objects(
    system_name, feed_name, first_date, last_date
) as table
select *
from delta_scan('r2://bikesharing-lakehouse/control/processed_objects')
where
    system = system_name
    and feed = feed_name
    and utc_date between first_date and last_date;

-- Small tables, read whole.

create or replace view gold.latest_station_count as
select * from delta_scan('r2://bikesharing-lakehouse/gold/latest_station_count');

create or replace view gold.fct_daily_fleet as
select * from delta_scan('r2://bikesharing-lakehouse/gold/fct_daily_fleet');

create or replace view silver.dim_station as
select * from delta_scan('r2://bikesharing-lakehouse/silver/dim_station');

create or replace view silver.dim_date as
select * from delta_scan('r2://bikesharing-lakehouse/silver/dim_date');

create or replace view silver.dim_time_of_day as
select * from delta_scan('r2://bikesharing-lakehouse/silver/dim_time_of_day');

create or replace view silver.dim_system as
select * from delta_scan('r2://bikesharing-lakehouse/silver/dim_system');

create or replace view silver.plus_p_list as
select * from delta_scan('r2://bikesharing-lakehouse/silver/plus_p_list');

create or replace view control.computed_days as
select * from delta_scan('r2://bikesharing-lakehouse/control/computed_days');
