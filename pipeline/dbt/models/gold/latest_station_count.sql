-- depends_on: {{ ref('station_stock') }}
-- The rows of the lakehouse extract below are read from the table of
-- station_stock, which this SQL does not reference. Declaring it makes dbt draw
-- the lineage from silver to gold instead of cutting it at the lakehouse.
--
-- The latest count of each station, in the fields of the published file
-- (d008 D2, Published file: the latest count of each station). The shell
-- writes the source with only the rows of each system's latest capture, so
-- this model selects columns and never decides which capture is the latest.
with

station_stock_latest as (

    select * from {{ source('lakehouse_extracts', 'station_stock_latest') }}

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
    from station_stock_latest

)

select * from final
