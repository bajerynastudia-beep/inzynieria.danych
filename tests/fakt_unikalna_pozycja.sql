select zamowienie_id, nr_pozycji
from {{ ref('fakt_sprzedaz') }}
group by zamowienie_id, nr_pozycji
having count(*) > 1
