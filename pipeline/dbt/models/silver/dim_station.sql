-- The versions of the stations that a batch adds or changes, against those
-- stored (d016, dim_station): an inferred member for a station counted before
-- its attributes arrive, its completion when they do, a new version when an
-- attribute or the +P list changes, the end of the version it replaces, and a
-- change processed late placed in its history. Each station's history is
-- rebuilt from the stored versions and the batch's captures, and only the rows
-- that differ from the stored ones come out, so a batch processed twice adds
-- nothing (ADR-0045, Catch-up in bounded batches).
with

stored as (

    select * from {{ source('lakehouse_extracts', 'dim_station_batch') }}

),

plus_p_list as (

    select * from {{ ref('plus_p_list') }}

),

information as (

    select * from {{ ref('stg_ambici__station_information') }}
    union all by name
    select * from {{ ref('stg_bicing__station_information') }}

),

status as (

    select
        system,
        station_id,
        captured_at
    from {{ ref('stg_ambici__station_status') }}
    union all by name
    select
        system,
        station_id,
        captured_at
    from {{ ref('stg_bicing__station_status') }}

),

stored_points as (

    -- A version's attributes, as one value, are null until they arrive.
    select
        station_key,
        system,
        station_id,
        valid_from,
        valid_to as stored_valid_to,
        has_plus_p as own_has_plus_p,
        true as is_stored,
        case
            when not is_inferred
                then {
                    'name': name,
                    'latitude': latitude,
                    'longitude': longitude,
                    'capacity': capacity,
                    'has_plus_p': has_plus_p
                }
        end as attributes
    from stored

),

observed_points as (

    -- +P comes from the current list: a station is in it only for AMBici, whose
    -- list it is (d016, plus_p_list).
    select
        null::varchar as station_key,
        information.system,
        information.station_id,
        information.captured_at as valid_from,
        null::timestamptz as stored_valid_to,
        plus_p_list.station_id is not null as own_has_plus_p,
        false as is_stored,
        {
            'name': information.name,
            'latitude': information.latitude,
            'longitude': information.longitude,
            'capacity': information.capacity,
            'has_plus_p': plus_p_list.station_id is not null
        } as attributes
    from information
    left join plus_p_list
        on
            information.system = 'ambici'
            and information.station_id = plus_p_list.station_id

),

first_known as (

    select
        system,
        station_id,
        min(valid_from) as valid_from
    from (
        select
            system,
            station_id,
            valid_from
        from stored_points
        union all
        select
            system,
            station_id,
            valid_from
        from observed_points
    ) as known
    group by system, station_id

),

inferred_points as (

    -- A station counted before any version of it starts gets an inferred member
    -- from its first count, so that no count is left without a version (d016,
    -- dim_station).
    select
        null::varchar as station_key,
        first_counted.system,
        first_counted.station_id,
        first_counted.valid_from,
        null::timestamptz as stored_valid_to,
        plus_p_list.station_id is not null as own_has_plus_p,
        false as is_stored,
        null as attributes
    from (
        select
            system,
            station_id,
            min(captured_at) as valid_from
        from status
        group by system, station_id
    ) as first_counted
    left join first_known
        on
            first_counted.system = first_known.system
            and first_counted.station_id = first_known.station_id
    left join plus_p_list
        on
            first_counted.system = 'ambici'
            and first_counted.station_id = plus_p_list.station_id
    where
        first_known.valid_from is null
        or first_counted.valid_from < first_known.valid_from

),

points as (

    select * from stored_points
    union all by name
    select * from observed_points
    union all by name
    select * from inferred_points

),

deduplicated as (

    -- A capture already applied starts a stored version, which wins.
    select *
    from points
    qualify
        row_number() over (
            partition by system, station_id, valid_from
            order by is_stored desc
        ) = 1

),

resolved as (

    -- An inferred member takes the attributes in force at its start, or else
    -- the first that arrive after it: that row is completed, not replaced.
    select
        *,
        coalesce(
            attributes,
            last_value(attributes ignore nulls) over (
                partition by system, station_id
                order by valid_from
                rows between unbounded preceding and current row
            ),
            first_value(attributes ignore nulls) over (
                partition by system, station_id
                order by valid_from
                rows between current row and unbounded following
            )
        ) as resolved_attributes
    from deduplicated

),

kept as (

    -- A capture starts a version only when its attributes differ from those in
    -- force before it; stored versions and inferred members are always kept.
    select *
    from resolved
    qualify
        is_stored
        or attributes is null
        or resolved_attributes
        is distinct from lag(resolved_attributes) over (
            partition by system, station_id
            order by valid_from
        )

),

versioned as (

    -- The last stored version of a batch of counts may end after the batch, at
    -- a version the extract does not hold, so it keeps its stored end.
    select
        *,
        coalesce(
            lead(valid_from) over (
                partition by system, station_id
                order by valid_from
            ),
            stored_valid_to
        ) as new_valid_to
    from kept

),

changed as (

    select *
    from versioned
    where
        not is_stored
        or new_valid_to is distinct from stored_valid_to
        or (attributes is null and resolved_attributes is not null)

),

final as (

    select
        -- The key is computed once, when the version is created, from its
        -- start written in UTC: DuckDB writes a timestamptz as text in the
        -- session's time zone (d016, dim_station).
        coalesce(
            station_key,
            {{ dbt_utils.generate_surrogate_key([
                'system',
                'station_id',
                "strftime(timezone('UTC', valid_from), '%Y-%m-%dT%H:%M:%S.%fZ')",
            ]) }}
        ) as station_key,
        system,
        station_id,
        coalesce(resolved_attributes['name'], 'Unknown') as name,  -- noqa: RF04
        resolved_attributes['latitude'] as latitude,
        resolved_attributes['longitude'] as longitude,
        resolved_attributes['capacity'] as capacity,
        coalesce(resolved_attributes['has_plus_p'], own_has_plus_p)
            as has_plus_p,
        resolved_attributes is null as is_inferred,
        valid_from,
        new_valid_to as valid_to,
        -- Every row names the run and the code that last wrote it, since rows
        -- outlive the run's logs (ADR-0043, Lineage at four levels).
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from changed

)

select * from final
