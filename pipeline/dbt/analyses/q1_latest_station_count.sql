-- How many bikes and free docks does each station have right now?
-- One row per station, with its last count, as the published file takes it.
with

stations as (

    select * from {{ ref('published_station_count') }}

),

final as (

    select
        system,
        station_id,
        name,
        num_vehicles_available,
        num_docks_available,
        is_renting,
        is_returning,
        is_frozen,
        captured_at
    from stations

)

select * from final
order by system, station_id
