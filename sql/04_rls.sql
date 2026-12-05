-- Zmień projekt i nazwy datasetów zgodnie z konfiguracją dbt.
-- Wszystkie datasety muszą znajdować się w tej samej lokalizacji BigQuery.
create schema if not exists `inzynieria-danych-513814.lunchlink_acl` options(location='EU');
create schema if not exists `inzynieria-danych-513814.lunchlink_reporting` options(location='EU');

create table if not exists `inzynieria-danych-513814.lunchlink_acl.dostep_miasto` (
    email string not null,
    miasto string not null
);

-- Konto bez przypisania miasta zwraca pusty zbiór. Uprawnienia edycji mapy ma administrator.
-- Uzupełnij mapę kontami zespołu. Różne przypisania do jednego konta sumują dostęp.
-- Widoki autoryzuj indywidualnie na datasetach lunchlink_dbt i lunchlink_acl.
-- Odbiorcy otrzymują uprawnienia odczytu wyłącznie do lunchlink_reporting.
for element in (
    select nazwa from unnest(['fakt_sprzedaz', 'dim_klienci', 'dim_produkty', 'dim_dostawcy']) nazwa
) do
    execute immediate format("""
        create or replace view `inzynieria-danych-513814.lunchlink_reporting.%s` as
        select g.*
        from `inzynieria-danych-513814.lunchlink_dbt.%s` g
        where exists (
            select 1 from `inzynieria-danych-513814.lunchlink_acl.dostep_miasto` a
            where lower(a.email) = lower(session_user()) and a.miasto = g.miasto
        )""", element.nazwa, element.nazwa);
end for;

-- Kalendarz jest wspólny dla wszystkich miast i nie zawiera danych klientów.
create or replace view `inzynieria-danych-513814.lunchlink_reporting.dim_data` as
select * from `inzynieria-danych-513814.lunchlink_dbt.dim_data`;
