-- depends_on: {{ ref('fct_system_capture') }}, {{ ref('dim_date') }}
-- The rows of the lakehouse extracts below are read from the tables of these
-- two models, which this SQL does not reference. Declaring them makes dbt draw
-- the lineage to this model instead of cutting it at the lakehouse.
--
-- The estimated fleet of each system and local day, and its moment of most use
-- (d016 D4, Estimated fleet and its share in use). The shell hands over only
-- days that have ended, so this model never decides whether one has.
with

captures as (

    select * from {{ source('lakehouse_extracts', 'fct_system_capture_day') }}

),

dates as (

    select * from {{ source('lakehouse_extracts', 'dim_date_days') }}

),

days as (

    -- Taken from every capture, so that a day whose captures are all left out
    -- below still has its row.
    select distinct
        system,
        local_date
    from captures

),

trusted_captures as (

    -- The vehicles at the stations that a capture with a volume drop misses
    -- would look in use.
    select
        system,
        local_date,
        captured_at,
        num_vehicles_at_stations,
        min(num_vehicles_at_stations) over (
            partition by system, local_date
        ) as day_minimum
    from captures
    where not has_volume_drop

),

measured as (

    select
        system,
        local_date,
        -- Hours are told apart in UTC, where the one that repeats when the
        -- clock goes back counts as two.
        count(
            distinct date_trunc('hour', timezone('UTC', captured_at))
        ) as num_hours,
        max(num_vehicles_at_stations) as most_vehicles_at_stations,
        min(num_vehicles_at_stations) as fewest_vehicles_at_stations,
        min(captured_at) filter (
            where num_vehicles_at_stations = day_minimum
        ) as fewest_vehicles_captured_at
    from trusted_captures
    group by
        system,
        local_date

),

judged as (

    -- Left joins: a day with no trusted capture has no hours, and one missing
    -- from the calendar has no verdict, which breaks the contract instead of
    -- passing as incomplete.
    select
        days.system,
        days.local_date,
        measured.most_vehicles_at_stations,
        measured.fewest_vehicles_at_stations,
        measured.fewest_vehicles_captured_at,
        coalesce(measured.num_hours, 0) = dates.hours_in_day as is_complete
    from days
    left join dates
        on days.local_date = dates.local_date
    left join measured
        on
            days.system = measured.system
            and days.local_date = measured.local_date

),

final as (

    select
        system,
        local_date,
        is_complete,
        case
            when is_complete then most_vehicles_at_stations
        end::integer as estimated_fleet,
        case
            when is_complete then fewest_vehicles_captured_at
        end as peak_use_captured_at,
        case
            when is_complete
                then most_vehicles_at_stations - fewest_vehicles_at_stations
        end::integer as peak_num_vehicles_in_use,
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from judged

)

select * from final
