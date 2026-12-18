-- The two systems the project follows, named as their operators write them
-- (d016, dim_date, dim_time_of_day and dim_system). The IDs are those of the
-- bronze keys.
with

systems as (

    select
        'ambici' as system,  -- noqa: RF04
        'AMBici' as name  -- noqa: RF04
    union all
    select
        'bicing' as system,  -- noqa: RF04
        'Bicing' as name  -- noqa: RF04

),

final as (

    select
        system,
        name,
        -- Every row names the run and the code that wrote it, since rows
        -- outlive the run's logs (ADR-0043, Lineage at four levels).
        '{{ var("run_id") }}' as run_id,
        '{{ var("code_version") }}' as code_version
    from systems

)

select * from final
