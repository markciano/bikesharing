-- What share of the fleet is in use right now?
-- One row per system and local hour of its latest complete day, with the mean
-- of the hour's captures.
with

fleet_use as (

    select
        *,
        hour(timezone('Europe/Madrid', captured_at)) as local_hour
    from {{ ref('latest_fleet_use') }}

),

final as (

    select
        system,
        local_date,
        local_hour,
        estimated_fleet,
        avg(num_vehicles_in_use) as mean_vehicles_in_use,
        avg(share_in_use) as mean_share_in_use
    from fleet_use
    group by system, local_date, local_hour, estimated_fleet

)

select * from final
order by system, local_hour
