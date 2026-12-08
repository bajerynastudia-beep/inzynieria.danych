{% for entity in ['klienci', 'dostawcy', 'produkty'] %}
select '{{ entity }}' as encja, id, valid_from
from (
    select id, valid_from, valid_to, is_active,
           lead(valid_from) over (partition by id order by valid_from) as nastepny,
           countif(is_active) over (partition by id) as aktywne
    from {{ ref('trf_' ~ entity ~ '_scd2') }}
)
where aktywne != 1 or valid_from is null or is_active is null
   or is_active != (valid_to is null)
   or (nastepny is null) != (valid_to is null)
   or valid_to < valid_from
   or date_add(valid_to, interval 1 day) != nastepny
{% if not loop.last %}union all{% endif %}
{% endfor %}
