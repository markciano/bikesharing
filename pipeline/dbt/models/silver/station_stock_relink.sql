-- depends_on: {{ ref('station_stock') }}
-- The rows of the lakehouse extract below are read from the table of
-- station_stock, which this SQL does not reference. Declaring it makes dbt draw
-- the lineage instead of cutting it at the lakehouse.
--
-- The stored counts whose station_key is not that of their station's version
-- in force at their capture, with the batch's versions applied to those stored,
-- each with that key (d016, run.py). It is derived from the data, not from what
-- the batch changed, so a batch cut after its dim_station commit relinks when
-- processed again; a count with no key yet is one of them, so the link of the
-- counts already stored is this same model with no batch (d016, Counts already
-- stored).
with

counts as (

    select * from {{ source('lakehouse_extracts', 'station_stock_since') }}

),

stored as (

    select * from {{ source('lakehouse_extracts', 'dim_station_batch') }}

),

built as (

    select * from {{ ref('dim_station') }}

),

versions as (

    -- A version the batch completes or ends replaces its stored row, which
    -- keeps its key (d016, dim_station).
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

in_force as (

    -- The instant of a change belongs to the new version (d016, dim_station).
    select
        counts.system,
        counts.station_id,
        counts.captured_at,
        counts.local_date,
        counts.station_key as stored_station_key,
        versions.station_key,
        -- Every count until the archive is loaded is captured in real time
        -- (d016, station_stock).
        coalesce(counts.is_from_archive, false) as is_from_archive
    from counts
    inner join versions
        on
            counts.system = versions.system
            and counts.station_id = versions.station_id
            and counts.captured_at >= versions.valid_from
            and (
                versions.valid_to is null
                or counts.captured_at < versions.valid_to
            )

),

final as (

    select
        system,
        station_id,
        captured_at,
        local_date,
        station_key,
        is_from_archive
    from in_force
    where stored_station_key is distinct from station_key

)

select * from final
