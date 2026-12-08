with najnowsze as (
    select *
    from {{ source("lunchlink", "produkty") }}
    qualify row_number() over (partition by id order by updated_at desc) = 1
)
select n.*, p.miasto
from najnowsze n
left join {{ ref('trf_dostawcy_scd1') }} p on p.id = n.dostawca_id
