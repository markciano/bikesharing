-- Whether a count of station_stock is frozen: a Bicing one whose station had
-- not reported for more than 1 h at the capture, about 20 of its signs of life
-- missed in a row. An AMBici count never is, since its last_reported is the feed
-- time (d016 D2, Frozen count). Every model that needs the mark takes it from
-- here, so that the threshold is set in one place.
{% macro is_frozen_count(system, last_reported, captured_at) %}
    (
        {{ system }} = 'bicing'
        and {{ last_reported }} < {{ captured_at }} - interval '1 hour'
    )
{% endmacro %}
