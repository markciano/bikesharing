-- The calendar days that the facts group by, one row per local day, with the
-- holidays of Spain and Catalonia from their two rules (d016, dim_date,
-- dim_time_of_day and dim_system). The range is the status archive's start to
-- 2035; a test narrows it through the two variables, and the pipeline sets
-- neither.
with

days as (

    select
        unnest(
            generate_series(
                '{{ var("dim_date_first_day", "2025-12-01") }}'::date,
                '{{ var("dim_date_last_day", "2035-12-31") }}'::date,
                interval 1 day
            )
        )::date as local_date

),

-- Easter Sunday of each year, by the anonymous Gregorian algorithm (Meeus,
-- Jones and Butcher): every step is an integer division or a remainder.
easter_a as (

    select
        year(local_date) as year,  -- noqa: RF04
        year(local_date) % 19 as a,
        year(local_date) // 100 as b,
        year(local_date) % 100 as c
    from days
    group by year(local_date)

),

easter_b as (

    select
        year,
        a,
        b,
        c,
        b // 4 as d,
        b % 4 as e,
        (b + 8) // 25 as f
    from easter_a

),

easter_c as (

    select
        year,
        a,
        c,
        d,
        e,
        (19 * a + b - d - (b - f + 1) // 3 + 15) % 30 as h
    from easter_b

),

easter_d as (

    select
        year,
        a,
        h,
        (32 + 2 * e + 2 * (c // 4) - h - c % 4) % 7 as l
    from easter_c

),

easter_sundays as (

    select
        year,
        make_date(
            year,
            (h + l - 7 * ((a + 11 * h + 22 * l) // 451) + 114) // 31,
            (h + l - 7 * ((a + 11 * h + 22 * l) // 451) + 114) % 31 + 1
        ) as easter_sunday
    from easter_d

),

calendar as (

    select
        days.local_date,
        easter_sundays.easter_sunday,
        isodow(days.local_date) as iso_weekday,
        -- A fixed holiday on a Sunday is neither kept nor moved to the Monday
        -- in Catalonia (d016, dim_date, dim_time_of_day and dim_system).
        (month(days.local_date), day(days.local_date)) in (
            (1, 1), (1, 6), (5, 1), (6, 24), (8, 15), (9, 11),
            (10, 12), (11, 1), (12, 6), (12, 8), (12, 25), (12, 26)
        ) as is_fixed_date
    from days
    inner join easter_sundays on year(days.local_date) = easter_sundays.year

),

final as (

    select
        local_date,
        year(local_date)::smallint as year,  -- noqa: RF04
        month(local_date)::smallint as month,  -- noqa: RF04
        day(local_date)::smallint as day,  -- noqa: RF04
        iso_weekday::smallint as iso_weekday,
        iso_weekday >= 6 as is_weekend,
        (is_fixed_date and iso_weekday != 7)
        or local_date in (easter_sunday - 2, easter_sunday + 1) as is_holiday,
        -- The length of a day is the time between its two local midnights,
        -- which is 23 or 25 hours when the clock changes.
        (
            (
                epoch(timezone('Europe/Madrid', (local_date + 1)::timestamp))
                - epoch(timezone('Europe/Madrid', local_date::timestamp))
            ) / 3600
        )::smallint as hours_in_day,
        -- Every row names the run and the code that wrote it, since rows
        -- outlive the run's logs (ADR-0043, Lineage at four levels).
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from calendar

)

select * from final
