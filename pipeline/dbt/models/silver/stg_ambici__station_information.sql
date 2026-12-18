-- AMBici's station attributes, one row per station and capture (d016 D8,
-- Published answers). AMBici publishes GBFS 2.3, with one name per station.
with

source as (

    select * from {{ source('bronze_ambici', 'station_information') }}

),

stations as (

    select
        {{ bronze_key('source.filename') }} as bronze_key,
        unnest(source.data.stations) as station
    from source

),

final as (

    select
        stations.bronze_key.system,
        stations.station.station_id,
        stations.bronze_key.captured_at,
        stations.station.lat as latitude,
        stations.station.lon as longitude,
        stations.station.capacity,
        -- Some names start with a space; the text is otherwise kept as
        -- published, as data (d016 D11, Security threats). The column keeps
        -- the station dimension's name.
        trim(stations.station.name) as name  -- noqa: RF04
    from stations

)

select * from final
