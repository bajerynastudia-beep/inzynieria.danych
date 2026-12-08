with najnowsze as (
    select *
    from {{ source("lunchlink", "zamowienia") }}
    qualify row_number() over (partition by id order by updated_at desc) = 1
)
select n.*, p.miasto
from najnowsze n
left join {{ ref('trf_klienci_scd1') }} p on p.id = n.klient_id
