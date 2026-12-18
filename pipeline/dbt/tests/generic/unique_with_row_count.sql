-- Fails on each value that several rows hold, and once, with the table's row count,
-- when the table does not hold exactly the given number of rows, an empty table
-- included: a key unique over a known number of rows, such as the minutes of a day.
-- dbt's `unique` does not count the rows, and dbt_utils compares row counts only
-- between two relations (d016, dim_date, dim_time_of_day and dim_system).
{% test unique_with_row_count(model, column_name, row_count) %}

    with

    repeated as (

        select
            {{ column_name }} as value,
            count(*) as row_count
        from {{ model }}
        group by {{ column_name }}
        having count(*) > 1

    ),

    total as (

        select count(*) as row_count from {{ model }}

    )

    select
        value,
        row_count
    from repeated
    union all
    select
        null as value,
        row_count
    from total
    where row_count != {{ row_count }}

{% endtest %}
