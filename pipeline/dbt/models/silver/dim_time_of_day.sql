-- The minutes of a local day that the facts group by, one row per minute
-- (d016, dim_date, dim_time_of_day and dim_system). A test narrows the range
-- through the two variables, and the pipeline sets neither.
with

minutes as (

    select
        unnest(
            range(
                {{ var("dim_time_of_day_first_minute", 0) }},
                {{ var("dim_time_of_day_last_minute", 1439) }} + 1
            )
        ) as local_minute

),

final as (

    select
        local_minute::smallint as local_minute,
        (local_minute // 60)::smallint as hour,  -- noqa: RF04
        (local_minute % 60)::smallint as minute,  -- noqa: RF04
        -- Every row names the run and the code that wrote it, since rows
        -- outlive the run's logs (ADR-0043, Lineage at four levels).
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from minutes

)

select * from final
