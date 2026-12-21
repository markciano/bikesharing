-- The last count of each station among those of the batch, for the upsert that
-- keeps the lakehouse's table: a station missing from a system's latest capture
-- keeps its row there (d016, latest_station_count).
with

batch_counts as (

    select
        system,
        station_id,
        num_vehicles_available,
        num_docks_available,
        is_renting,
        is_returning,
        last_reported,
        captured_at
    from {{ ref('station_stock') }}

),

stored_counts as (

    select
        system,
        station_id,
        num_vehicles_available,
        num_docks_available,
        is_renting,
        is_returning,
        last_reported,
        captured_at
    from {{ source('lakehouse_extracts', 'station_stock_day') }}

),

counts as (

    -- One of the two is always empty: a run reads the batch's counts and the
    -- first load of gold the stored ones, so both compute the table with the
    -- same SQL (d016, First load of gold).
    select * from batch_counts
    union all by name
    select * from stored_counts

),

latest as (

    -- rank and not row_number, so that a station counted twice in one capture
    -- gives two rows, which the uniqueness test stops, instead of one picked in
    -- silence.
    select *
    from counts
    qualify
        rank() over (
            partition by system, station_id
            order by captured_at desc
        ) = 1

),

final as (

    select
        system,
        station_id,
        num_vehicles_available,
        num_docks_available,
        is_renting,
        is_returning,
        last_reported,
        captured_at,
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from latest

)

select * from final
