-- When is each station full or empty, and for how long?
-- One row per station and type of episode, of those that started in the month
-- read, the stations with the most time empty or full first.
with

episodes as (

    select * from {{ source('lakehouse_extracts', 'fct_episode_month') }}

),

stations as (

    select * from {{ source('lakehouse_extracts', 'dim_station_current') }}

),

final as (

    select
        episodes.system,
        episodes.station_id,
        stations.name,
        episodes.episode_type,
        count(*) as num_episodes,
        sum(episodes.duration_minutes) / 60 as total_hours,
        avg(episodes.duration_minutes) as mean_minutes,
        max(episodes.duration_minutes) as longest_minutes,
        -- These may have lasted longer than their duration says.
        count(*) filter (
            where episodes.is_duration_minimum
        ) as num_minimum_durations,
        -- In Barcelona's local time; the earliest hour in a tie.
        mode(
            episodes.local_minute // 60
            order by episodes.local_minute
        ) as commonest_start_hour
    from episodes
    left join stations
        on
            episodes.system = stations.system
            and episodes.station_id = stations.station_id
    group by
        episodes.system,
        episodes.station_id,
        stations.name,
        episodes.episode_type

)

select * from final
order by total_hours desc, station_id asc, episode_type asc
