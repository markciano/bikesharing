-- Fails on each version of a slowly changing dimension that does not end where the
-- next version of its entity starts, that ends before it starts, or that is the last
-- and not open: one version in force at each instant, with no gap or overlap. The
-- model holds only the versions a batch adds or changes, so the test applies them to
-- the stored ones first: a model row replaces the stored row with its key (d016,
-- dim_station). dbt_utils' mutually_exclusive_ranges reads a single relation.
{% test has_one_version_in_force(model, stored, key, entity) %}

    with

    applied as (

        select * from {{ model }}
        union all by name
        select * from {{ stored }}
        where {{ key }} not in (select model_rows.{{ key }} from {{ model }} as model_rows)

    ),

    ordered as (

        select
            {{ key }},
            {{ entity | join(', ') }},
            valid_from,
            valid_to,
            lead(valid_from) over (
                partition by {{ entity | join(', ') }} order by valid_from
            ) as next_valid_from
        from applied

    )

    select
        {{ key }},
        {{ entity | join(', ') }},
        valid_from,
        valid_to,
        next_valid_from
    from ordered
    where
        valid_to is distinct from next_valid_from
        or valid_to <= valid_from

{% endtest %}
