with najnowsze as (
    select *
    from {{ source("lunchlink", "pozycje_zamowienia") }}
    qualify row_number() over (partition by zamowienie_id, nr_pozycji order by updated_at desc) = 1
)
select n.*, p.miasto
from najnowsze n
left join {{ ref('trf_zamowienia_scd1') }} p on p.id = n.zamowienie_id
