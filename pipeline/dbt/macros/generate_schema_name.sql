{#-
    Overrides dbt's macro of the same name to build each model in the schema its
    folder states (silver, quality or gold). By default dbt prefixes a custom
    schema with the target's one (main_silver); here the schema is used as is.
    A model with no schema of its own keeps the target's.
-#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
