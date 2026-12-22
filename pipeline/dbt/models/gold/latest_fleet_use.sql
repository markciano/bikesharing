-- depends_on: {{ ref('fct_system_capture') }}, {{ ref('fct_daily_fleet') }}
-- The rows of the lakehouse extracts below are read from the tables of these
-- two models, which this SQL does not reference. Declaring them makes dbt draw
-- the lineage to this model instead of cutting it at the lakehouse.
--
-- The use of the fleet at each capture of each system's latest complete day
-- (d016 D4, Estimated fleet and its share in use).
with

daily_fleet as (

    select * from {{ source('lakehouse_extracts', 'fct_daily_fleet_all') }}

),

captures as (

    select * from {{ source('lakehouse_extracts', 'fct_system_capture_day') }}

),

latest_complete_days as (

    select
        system,
        local_date,
        estimated_fleet
    from daily_fleet
    where is_complete
    qualify
        row_number() over (
            partition by system
            order by local_date desc
        ) = 1

),

used as (

    -- The vehicles at the stations that a capture with a volume drop misses
    -- would look in use.
    select
        captures.system,
        captures.captured_at,
        latest_complete_days.local_date,
        latest_complete_days.estimated_fleet,
        latest_complete_days.estimated_fleet
        - captures.num_vehicles_at_stations as num_vehicles_in_use
    from captures
    inner join latest_complete_days
        on
            captures.system = latest_complete_days.system
            and captures.local_date = latest_complete_days.local_date
    where not captures.has_volume_drop

),

final as (

    select
        system,
        captured_at,
        local_date,
        estimated_fleet,
        num_vehicles_in_use,
        num_vehicles_in_use / estimated_fleet as share_in_use
    from used

)

select * from final
