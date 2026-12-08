-- Zmień projekt i nazwy datasetów zgodnie z konfiguracją dbt.
-- Wszystkie datasety muszą znajdować się w tej samej lokalizacji BigQuery.
create schema if not exists `inzynieria-danych-513814.lunchlink_acl` options(location='US');
create schema if not exists `inzynieria-danych-513814.lunchlink_reporting` options(location='US');

create table if not exists `inzynieria-danych-513814.lunchlink_acl.dostep_miasto` (
    email string not null,
    miasto string not null
);

-- Konto bez przypisania miasta zwraca pusty zbiór. Uprawnienia edycji mapy ma administrator.
-- Uzupełnij mapę kontami zespołu. Różne przypisania do jednego konta sumują dostęp.
-- Widoki autoryzuj indywidualnie na datasetach lunchlink_dbt i lunchlink_acl.
-- Odbiorcy otrzymują uprawnienia odczytu wyłącznie do lunchlink_reporting.
create or replace view `inzynieria-danych-513814.lunchlink_reporting.fakt_sprzedaz` as
select f.* from `inzynieria-danych-513814.lunchlink_dbt.fakt_sprzedaz` f
where exists (
    select 1 from `inzynieria-danych-513814.lunchlink_acl.dostep_miasto` a
    where lower(a.email) = lower(session_user()) and a.miasto = f.miasto
);

-- Udostępnij wersję wymiaru tylko wtedy, gdy jest potrzebna do widocznej pozycji.
for wymiar in (
    select * from unnest([
      struct('dim_klienci' as nazwa, 'klient_sk' as klucz),
      struct('dim_produkty' as nazwa, 'produkt_sk' as klucz),
      struct('dim_dostawcy' as nazwa, 'dostawca_sk' as klucz)])
) do
    execute immediate format("""
      create or replace view `inzynieria-danych-513814.lunchlink_reporting.%s` as
      select d.* from `inzynieria-danych-513814.lunchlink_dbt.%s` d
      where exists (
          select 1 from `inzynieria-danych-513814.lunchlink_reporting.fakt_sprzedaz` f
          where f.%s = d.%s
      )""", wymiar.nazwa, wymiar.nazwa, wymiar.klucz, wymiar.klucz);
end for;

-- Kalendarz jest wspólny dla wszystkich miast i nie zawiera danych klientów.
create or replace view `inzynieria-danych-513814.lunchlink_reporting.dim_data` as
select * from `inzynieria-danych-513814.lunchlink_dbt.dim_data`;
