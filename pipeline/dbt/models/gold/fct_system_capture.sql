-- Each capture of a system summed from the counts of its stations (d016,
-- fct_system_capture). It stores counts, not shares, so that the share of any
-- period is the sum of one count over the sum of the other.
with

batch_counts as (

    select
        system,
        captured_at,
        local_date,
        local_minute,
        num_vehicles_available,
        num_docks_available,
        num_vehicles_disabled,
        num_docks_disabled,
        last_reported,
        last_updated,
        station_key,
        is_from_archive
    from {{ ref('station_stock') }}

),

stored_counts as (

    select
        system,
        captured_at,
        local_date,
        local_minute,
        num_vehicles_available,
        num_docks_available,
        num_vehicles_disabled,
        num_docks_disabled,
        last_reported,
        last_updated,
        station_key,
        is_from_archive
    from {{ source('lakehouse_extracts', 'station_stock_day') }}

),

stored_versions as (

    select * from {{ source('lakehouse_extracts', 'dim_station_batch') }}

),

built_versions as (

    select * from {{ ref('dim_station') }}

),

capture_volume as (

    select * from {{ ref('capture_volume') }}

),

counts as (

    -- One of the two is always empty: a run reads the batch's counts and the
    -- first load of gold the stored ones, so both compute the table with the
    -- same SQL (d016, First load of gold).
    select * from batch_counts
    union all by name
    select * from stored_counts

),

versions as (

    -- A version the batch adds or changes replaces its stored row, which keeps
    -- its key (d016, dim_station).
    select
        built_versions.station_key,
        built_versions.capacity,
        built_versions.has_plus_p
    from built_versions
    union all
    select
        stored_versions.station_key,
        stored_versions.capacity,
        stored_versions.has_plus_p
    from stored_versions
    left join built_versions
        on stored_versions.station_key = built_versions.station_key
    where built_versions.station_key is null

),

judged as (

    select
        counts.*,
        versions.capacity,
        {{ is_frozen_count(
            'counts.system', 'counts.last_reported', 'counts.captured_at'
        ) }} as is_frozen,
        -- A +P station holds more bikes than docks by design, and a Bicing
        -- station out of service has no known number of vehicles (d016,
        -- fct_system_capture).
        (
            not versions.has_plus_p
            and versions.capacity is not null
            and counts.num_vehicles_available is not null
        ) as is_compared
    from counts
    -- A left join, so that a count with no version still counts as a station
    -- of its capture.
    left join versions
        on counts.station_key = versions.station_key

),

summed as (

    -- The columns that every count of a capture shares are part of the
    -- grouping, so that a capture whose counts disagree gives two rows, which
    -- the uniqueness test stops, instead of one value picked in silence.
    select
        system,
        captured_at,
        local_date,
        local_minute,
        last_updated,
        is_from_archive,
        count(*) as num_stations,
        count(*) filter (where is_frozen) as num_stations_frozen,
        count(*) filter (where is_compared) as num_stations_compared,
        count(*) filter (
            where is_compared
            and num_vehicles_available
            + num_docks_available
            + coalesce(num_vehicles_disabled, 0)
            + coalesce(num_docks_disabled, 0)
            > capacity
        ) as num_stations_over_capacity,
        sum(
            coalesce(num_vehicles_available, 0)
            + coalesce(num_vehicles_disabled, 0)
        ) as num_vehicles_at_stations
    from judged
    group by
        system,
        captured_at,
        local_date,
        local_minute,
        last_updated,
        is_from_archive

),

final as (

    select
        summed.system,
        summed.captured_at,
        summed.local_date,
        summed.local_minute,
        summed.num_stations::integer as num_stations,
        -- Null, not 0, for AMBici: its feed cannot tell a frozen count.
        case
            when summed.system = 'bicing'
                then summed.num_stations_frozen::integer
        end as num_stations_frozen,
        summed.num_stations_compared::integer as num_stations_compared,
        summed.num_stations_over_capacity::integer
            as num_stations_over_capacity,
        epoch(summed.captured_at - summed.last_updated)::double
            as lateness_seconds,
        summed.num_vehicles_at_stations::integer as num_vehicles_at_stations,
        -- A capture with no verdict breaks the contract, which stops the
        -- batch, instead of passing as one with no drop.
        capture_volume.status = 'drop' as has_volume_drop,
        summed.is_from_archive,
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from summed
    left join capture_volume
        on
            summed.system = capture_volume.system
            and summed.captured_at = capture_volume.captured_at

)

select * from final
