-- depends_on: {{ ref('latest_station_count') }}
-- The rows of the lakehouse extract below are read from the table of
-- latest_station_count, which this SQL does not reference. Declaring it makes
-- dbt draw the lineage up to the published file instead of cutting it at the
-- lakehouse.
--
-- The rows of the published file, with only the fields it publishes (d016,
-- Published file).
with

latest_station_count_all as (

    select * from {{ source('lakehouse_extracts', 'latest_station_count_all') }}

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
        captured_at
    from latest_station_count_all

)

select * from final
