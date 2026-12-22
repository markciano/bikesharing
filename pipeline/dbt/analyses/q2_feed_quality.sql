-- Do the feeds arrive on time and complete?
-- One row per system and figure of the month read: DQM7, DQM5, DQM8 and DQM9 of
-- the quality catalog, in the order of the columns of `measured`.
with

captures as (

    select * from {{ source('lakehouse_extracts', 'fct_system_capture_month') }}

),

measured as (

    select
        system,
        -- A month's minutes are those between its local midnights, since the
        -- months of a clock change have one hour more or less. A capture taken
        -- from the archive does not show that the pipeline captured the minute.
        count(distinct date_trunc('minute', captured_at))
        filter (where not is_from_archive)
        / (
            epoch(
                timezone(
                    'Europe/Madrid',
                    date_trunc('month', min(local_date))::timestamp
                    + interval 1 month
                )
            )
            - epoch(
                timezone(
                    'Europe/Madrid',
                    date_trunc('month', min(local_date))::timestamp
                )
            )
        )
        * 60 as share_of_minutes_captured,
        -- The maximum tells whether every capture met its target, and the 99th
        -- percentile whether those that missed it were a few or the usual.
        max(num_stations_frozen)::double as max_stations_frozen,
        quantile_disc(num_stations_frozen, 0.99)::double as p99_stations_frozen,
        max(lateness_seconds) as max_lateness_seconds,
        quantile_disc(lateness_seconds, 0.99) as p99_lateness_seconds,
        -- The share of the month is the sum of one count over the sum of the
        -- other; the mean of each capture's share would give another result.
        sum(num_stations_over_capacity)
        / sum(num_stations_compared) as share_of_stations_over_capacity
    from captures
    group by system

),

final as (

    select
        system,
        'share_of_minutes_captured' as indicator,
        share_of_minutes_captured as indicator_value
    from measured
    union all
    select
        system,
        'max_stations_frozen' as indicator,
        max_stations_frozen as indicator_value
    from measured
    -- AMBici's feed cannot tell a frozen count, so it has no such indicator.
    where max_stations_frozen is not null
    union all
    select
        system,
        'p99_stations_frozen' as indicator,
        p99_stations_frozen as indicator_value
    from measured
    where p99_stations_frozen is not null
    union all
    select
        system,
        'max_lateness_seconds' as indicator,
        max_lateness_seconds as indicator_value
    from measured
    union all
    select
        system,
        'p99_lateness_seconds' as indicator,
        p99_lateness_seconds as indicator_value
    from measured
    union all
    select
        system,
        'share_of_stations_over_capacity' as indicator,
        share_of_stations_over_capacity as indicator_value
    from measured

)

select * from final
order by system, indicator
