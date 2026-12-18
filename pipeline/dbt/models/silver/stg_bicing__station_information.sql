-- Bicing's station attributes, one row per station and capture (d016 D8,
-- Published answers). Bicing publishes GBFS 3.0, with each name localised.
with

source as (

    select * from {{ source('bronze_bicing', 'station_information') }}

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
        -- The Catalan name, the city's own language; all five languages carry
        -- the same text (d005 D12, Station names). Some names start or end
        -- with a space; the text is otherwise kept as published, as data
        -- (d016 D11, Security threats). The column keeps the station
        -- dimension's name.
        trim(
            list_filter(
                stations.station.name,
                lambda localised: localised.language = 'ca'
            )[1].text
        ) as name  -- noqa: RF04
    from stations

)

select * from final
