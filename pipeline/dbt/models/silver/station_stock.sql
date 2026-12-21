-- The station stock of both systems, one row per station and capture (d008 D1,
-- First version of the station stock), with its calendar keys, its lineage and
-- the key of its station's version in force at the capture.
with

ambici as (

    select * from {{ ref('stg_ambici__station_status') }}

),

bicing as (

    select * from {{ ref('stg_bicing__station_status') }}

),

unioned as (

    -- By name, so that each column of one system meets its peer whatever the
    -- order each staging model selects them in.
    select * from ambici
    union all by name
    select * from bicing

),

localized as (

    select
        *,
        -- Instants stay in UTC; the local calendar keys group facts by the day
        -- and minute people in Barcelona live (ADR-0041, Timestamps are stored
        -- in UTC, calendar keys in local time).
        timezone('Europe/Madrid', captured_at) as captured_at_local
    from unioned

),

stored as (

    select * from {{ source('lakehouse_extracts', 'dim_station_batch') }}

),

built as (

    select * from {{ ref('dim_station') }}

),

versions as (

    -- A version the batch adds or changes replaces its stored row, which keeps
    -- its key (d016, dim_station).
    select
        built.station_key,
        built.system,
        built.station_id,
        built.valid_from,
        built.valid_to
    from built
    union all
    select
        stored.station_key,
        stored.system,
        stored.station_id,
        stored.valid_from,
        stored.valid_to
    from stored
    left join built
        on stored.station_key = built.station_key
    where built.station_key is null

),

final as (

    select
        localized.system,
        localized.station_id,
        localized.captured_at,
        localized.captured_at_local::date as local_date,
        (
            60 * hour(localized.captured_at_local)
            + minute(localized.captured_at_local)
        )::smallint as local_minute,
        localized.num_vehicles_available,
        localized.num_docks_available,
        localized.num_vehicles_disabled,
        localized.num_docks_disabled,
        localized.is_installed,
        localized.is_renting,
        localized.is_returning,
        localized.last_reported,
        localized.last_updated,
        -- Every row names the run and the code that wrote it, since rows
        -- outlive the run's logs (ADR-0043, Lineage at four levels).
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version,
        versions.station_key,
        -- Every count until the archive is loaded is captured in real time
        -- (d016, station_stock).
        false as is_from_archive
    from localized
    -- A left join, so that a count with no version breaks the contract, which
    -- stops the batch, instead of being dropped. The instant of a change
    -- belongs to the new version (d016, dim_station).
    left join versions
        on
            localized.system = versions.system
            and localized.station_id = versions.station_id
            and localized.captured_at >= versions.valid_from
            and (
                versions.valid_to is null
                or localized.captured_at < versions.valid_to
            )

)

select * from final
