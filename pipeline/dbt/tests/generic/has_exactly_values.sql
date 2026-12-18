-- Fails on each listed value that no row or several rows hold, and on each value
-- held that the list does not name, a null included: the column holds exactly the
-- listed values, once each, such as a fixed dimension's keys. dbt's
-- `accepted_values` checks only that no other value appears, and dbt_utils has no
-- test that also checks each one is present once (d016, dim_date, dim_time_of_day
-- and dim_system).
{% test has_exactly_values(model, column_name, values) %}

    with

    expected as (

        {% for value in values %}
            select {{ dbt.string_literal(value) }} as value
            {% if not loop.last %}union all{% endif %}
        {% endfor %}

    ),

    held as (

        select
            {{ column_name }} as value,
            count(*) as row_count
        from {{ model }}
        group by {{ column_name }}

    )

    select
        coalesce(expected.value, held.value) as value,
        coalesce(held.row_count, 0) as row_count
    from expected
    full outer join held on expected.value = held.value
    where expected.value is null or held.row_count is distinct from 1

{% endtest %}
