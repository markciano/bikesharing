-- depends_on: {{ ref('latest_station_count') }}, {{ ref('dim_station') }}
-- The rows of the lakehouse extracts below are read from the tables of
-- latest_station_count and dim_station, which this SQL does not reference.
-- Declaring them makes dbt draw the lineage up to the published file instead of
-- cutting it at the lakehouse.
--
-- The rows of the published file, with only the fields it publishes (d016,
-- Published file).
with

latest_station_count_all as (

    select * from {{ source('lakehouse_extracts', 'latest_station_count_all') }}

),

dim_station_current as (

    select * from {{ source('lakehouse_extracts', 'dim_station_current') }}

),

final as (

    select
        latest_station_count_all.system,
        latest_station_count_all.station_id,
        latest_station_count_all.num_vehicles_available,
        latest_station_count_all.num_docks_available,
        latest_station_count_all.is_renting,
        latest_station_count_all.is_returning,
        latest_station_count_all.last_reported,
        latest_station_count_all.captured_at,
        dim_station_current.name,
        dim_station_current.latitude,
        dim_station_current.longitude,
        dim_station_current.capacity,
        dim_station_current.has_plus_p,
        {{ is_frozen_count(
            'latest_station_count_all.system',
            'latest_station_count_all.last_reported',
            'latest_station_count_all.captured_at'
        ) }} as is_frozen
    from latest_station_count_all
    -- Every counted station has a version. If one lacked it, its null name
    -- would break the file's schema and keep the last valid file published,
    -- while an inner join would drop the station with no sign of it.
    left join dim_station_current
        on
            latest_station_count_all.system = dim_station_current.system
            and latest_station_count_all.station_id
            = dim_station_current.station_id

)

select * from final
