-- Jeden wiersz na wersję i dzień. Domyślny koniec zakresu to dziś w Polsce.
select base.* except (produkty_sk), day as reference_date
from {{ ref('trf_produkty_scd2') }} as base
cross join unnest(generate_date_array(
    base.valid_from,
    least(coalesce(base.valid_to, current_date('Europe/Warsaw')), current_date('Europe/Warsaw'))
)) as day
