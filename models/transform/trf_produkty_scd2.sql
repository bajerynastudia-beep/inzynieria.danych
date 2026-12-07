{{
    config(
        materialized = 'table'
    )
}}

-- ekstrakcja daty z timestampu dla kolumny updated_at
with base as (

    select *, 
        DATE(updated_at, 'Europe/Warsaw') as reference_date
    from {{ source("lunchlink", "produkty") }}

),

-- ustalenie ostatniej wersji każdego rekordu dla danego dnia
last_version_per_day as (

    select *
    from base
    qualify row_number() over (partition by id, reference_date order by updated_at desc) = 1

),

-- dodanie kolumn valid_from i valid_to, typowych dla SCD typu 2
porownane as (
    select *,
        lag(to_json_string(struct(dostawca_id, nazwa, cena, kategoria)))
            over (partition by id order by reference_date) as poprzedni_stan,
        to_json_string(struct(dostawca_id, nazwa, cena, kategoria)) as stan
    from last_version_per_day
),

version_bounds as (

    select
        id,
        dostawca_id, nazwa, cena, kategoria,
        reference_date,
        reference_date as valid_from,
        lead(reference_date) over (partition by id order by reference_date) - 1 as valid_to
    from porownane
    where poprzedni_stan is distinct from stan

)

-- dodanie klucza zastępczego (ang. surrogate key) i flagi aktywnej wersji
select
    to_hex(md5(concat(cast(v.id as string), ':', cast(reference_date as string)))) as produkty_sk,
    v.id,
    v.dostawca_id, v.nazwa, v.cena, v.kategoria, d.miasto,
    valid_from,
    valid_to,
    case when valid_to is null then true else false end as is_active
from version_bounds v
left join {{ ref('trf_dostawcy_scd1') }} d on d.id = v.dostawca_id
