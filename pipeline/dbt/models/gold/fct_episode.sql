-- depends_on: {{ ref('station_stock') }}
-- The counts of the lakehouse extract below are read from the table of this
-- model, which this SQL does not reference. Declaring it makes dbt draw the
-- lineage to this model instead of cutting it at the lakehouse.
--
-- The empty and full episodes of a system that start or go on in one local day
-- (d016 D3, Empty and full episodes). Besides the day's counts it reads those
-- of the last minutes before it, which only tell what came before the day's
-- first ones.
with

counts as (

    select
        system,
        station_id,
        captured_at,
        local_date,
        local_minute,
        num_vehicles_available,
        num_docks_available,
        is_renting,
        is_returning,
        station_key,
        {{ is_frozen_count('system', 'last_reported', 'captured_at') }}
            as is_frozen
    from {{ source('lakehouse_extracts', 'station_stock_day') }}

),

running_episodes as (

    select * from {{ source('lakehouse_extracts', 'fct_episode_running') }}

),

days as (

    -- The counts start at most the longest gap before the day, so the first one
    -- plus that gap always falls in it. The latest date would be the day before
    -- when the system has no count in the day, and its last minutes would be
    -- computed again with no context.
    select
        system,
        timezone(
            'Europe/Madrid',
            min(captured_at) + to_minutes({{ var('episode_max_gap_minutes') }})
        )::date as local_date,
        max(captured_at) as last_captured_at
    from counts
    group by system

),

typed_counts as (

    select
        system,
        station_id,
        'Empty' as episode_type,
        captured_at,
        local_date,
        local_minute,
        station_key,
        num_vehicles_available as num_available,
        is_renting and not is_frozen as is_valid
    from counts
    union all
    select
        system,
        station_id,
        'Full' as episode_type,
        captured_at,
        local_date,
        local_minute,
        station_key,
        num_docks_available as num_available,
        is_returning and not is_frozen as is_valid
    from counts

),

last_counts_before_day as (

    select
        counts.system,
        counts.station_id,
        max(counts.captured_at) as captured_at
    from counts
    inner join days
        on counts.system = days.system
    where counts.local_date < days.local_date
    group by
        counts.system,
        counts.station_id

),

open_episodes as (

    -- The episodes that were running when the day began, each as one more count
    -- at the last one it had then. When the day is computed again, the stored
    -- episode may already end in it, so its last count before the day is taken,
    -- and one that starts in the day is left to its counts: the result is the
    -- same.
    select
        running_episodes.system,
        running_episodes.station_id,
        running_episodes.episode_type,
        running_episodes.started_at,
        running_episodes.station_key,
        running_episodes.local_date,
        running_episodes.local_minute,
        running_episodes.is_start_seen,
        least(
            running_episodes.ended_at, last_counts_before_day.captured_at
        ) as captured_at
    from running_episodes
    inner join days
        on running_episodes.system = days.system
    left join last_counts_before_day
        on
            running_episodes.system = last_counts_before_day.system
            and running_episodes.station_id = last_counts_before_day.station_id
    where running_episodes.local_date < days.local_date

),

steps as (

    -- A count before the day is context: it belongs to an episode only through
    -- the open one, which takes its place.
    select
        system,
        station_id,
        episode_type,
        captured_at,
        started_at,
        station_key,
        local_date,
        local_minute,
        is_start_seen,
        true as is_in_state,
        false as is_out_of_state,
        true as is_recorded
    from open_episodes
    union all
    select
        typed_counts.system,
        typed_counts.station_id,
        typed_counts.episode_type,
        typed_counts.captured_at,
        typed_counts.captured_at as started_at,
        typed_counts.station_key,
        typed_counts.local_date,
        typed_counts.local_minute,
        null as is_start_seen,
        -- An unknown number shows neither state, so it cuts an episode.
        coalesce(
            typed_counts.is_valid and typed_counts.num_available = 0, false
        ) as is_in_state,
        coalesce(
            typed_counts.is_valid and typed_counts.num_available > 0, false
        ) as is_out_of_state,
        typed_counts.local_date = days.local_date as is_recorded
    from typed_counts
    inner join days
        on typed_counts.system = days.system
    left join open_episodes
        on
            typed_counts.system = open_episodes.system
            and typed_counts.station_id = open_episodes.station_id
            and typed_counts.episode_type = open_episodes.episode_type
    where
        typed_counts.local_date = days.local_date
        or open_episodes.system is null

),

neighbours as (

    select
        *,
        lag(captured_at) over station_counts
        >= captured_at - to_minutes({{ var('episode_max_gap_minutes') }})
            as is_previous_near,
        lag(is_in_state and is_recorded) over station_counts
            as is_previous_recorded,
        lag(is_out_of_state) over station_counts as is_previous_out_of_state,
        lead(captured_at) over station_counts as next_captured_at,
        lead(captured_at) over station_counts
        <= captured_at + to_minutes({{ var('episode_max_gap_minutes') }})
            as is_next_near,
        lead(is_out_of_state) over station_counts as is_next_out_of_state
    from steps
    window
        station_counts as (
            partition by system, station_id, episode_type
            order by captured_at
        )

),

episode_counts as (

    select
        *,
        not coalesce(is_previous_near and is_previous_recorded, false)
            as is_first,
        coalesce(is_previous_near and is_previous_out_of_state, false)
            as is_preceded_by_available,
        case
            when is_next_near and is_next_out_of_state then next_captured_at
        end as ending_captured_at
    from neighbours
    where is_in_state and is_recorded

),

numbered as (

    select
        *,
        count(*) filter (where is_first) over (
            partition by system, station_id, episode_type
            order by captured_at
        ) as episode_number
    from episode_counts

),

episodes as (

    select
        system,
        station_id,
        episode_type,
        min(started_at) as started_at,
        arg_min(station_key, captured_at) as station_key,
        arg_min(local_date, captured_at) as local_date,
        arg_min(local_minute, captured_at) as local_minute,
        arg_min(
            coalesce(is_start_seen, is_preceded_by_available), captured_at
        ) as is_start_seen,
        max(captured_at) as last_captured_at,
        max(ending_captured_at) as ending_captured_at,
        bool_or(next_captured_at is null) as is_last_of_station
    from numbered
    group by
        system,
        station_id,
        episode_type,
        episode_number

),

final as (

    select
        episodes.system,
        episodes.station_id,
        episodes.episode_type,
        episodes.started_at,
        episodes.station_key,
        episodes.local_date,
        episodes.local_minute,
        coalesce(episodes.ending_captured_at, episodes.last_captured_at)
            as ended_at,
        -- Taken from the instants, since the difference of two timestamps
        -- counts in calendar days, which last 23 or 25 h when the clock
        -- changes.
        (
            (epoch_us(ended_at) - epoch_us(episodes.started_at)) / 60000000
        )::double as duration_minutes,
        episodes.is_start_seen,
        (
            episodes.ending_captured_at is null
            or not episodes.is_start_seen
        ) as is_duration_minimum,
        (
            episodes.is_last_of_station
            and episodes.last_captured_at
            >= days.last_captured_at
            - to_minutes({{ var('episode_max_gap_minutes') }})
        ) as is_running,
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from episodes
    inner join days
        on episodes.system = days.system

)

select * from final
