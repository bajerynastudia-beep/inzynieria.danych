# LunchLink – hurtownia danych

LunchLink obsługuje zamówienia posiłków od dostawców. Źródłem operacyjnym jest PostgreSQL (Neon), landing i hurtownia działają w BigQuery, a transformacje wykonuje dbt.

## Model źródła i kolejność ładowania

```mermaid
erDiagram
    DOSTAWCY ||--o{ PRODUKTY : oferuje
    KLIENCI ||--o{ ZAMOWIENIA : sklada
    ZAMOWIENIA ||--o{ POZYCJE_ZAMOWIENIA : zawiera
    PRODUKTY ||--o{ POZYCJE_ZAMOWIENIA : wystepuje_w
```

Dostawcy → klienci → produkty → zamówienia → pozycje zamówień. Ostatnia tabela ma klucz złożony `(zamowienie_id, nr_pozycji)`. Skrypt [01_zrodlo.sql](sql/01_zrodlo.sql) tworzy tabele i zasila je przykładowymi danymi. Uruchom go w pustej bazie demonstracyjnej. Skrypt [02_trigger_cdc.sql](sql/02_trigger_cdc.sql) instaluje na pięciu tabelach trigger ustawiający `updated_at` przy INSERT i UPDATE. Konto ładowania w Neon potrzebuje odczytu tabel i uprawnień do blokady SHARE (np. właściciel tabel w bazie demonstracyjnej).

## Uruchomienie

1. W Neon wykonaj kolejno skrypty 01 i 02. W BigQuery utwórz dataset landing w lokalizacji wykorzystywanej przez dbt.
2. Zainstaluj zależności poleceniem `python -m pip install -r requirements.txt`. Ustaw `NEON_CONNECTION_STRING`, `GOOGLE_APPLICATION_CREDENTIALS`, `BQ_PROJECT_ID`, `BQ_DATASET` i `BQ_LOCATION`. Ustaw też `SOURCE_TABLE` i `BQ_TABLE` na nazwę danej tabeli przed każdym uruchomieniem `python extract_load.py` w kolejności z diagramu.
3. Tryb wybiera `LOAD_MODE` (`incremental` domyślnie, `full_refresh` do pełnej migawki). W GitHub Actions wybierz tryb w formularzu workflow. Istniejące sekrety mają nazwy `NEON_API_KEY` (łańcuch PostgreSQL) i `GCP_SA_KEY` (klucz konta usługi). Workflow używa projektu i datasetu wpisanego w pliku YAML. W demonstracji kieruj odświeżenie do osobnego datasetu, ponieważ zastępuje ono także historię wersji.
4. Uruchom `dbt build --profiles-dir config`. Profil korzysta z Application Default Credentials i zapisuje modele w `DBT_DATASET` (domyślnie `lunchlink_dbt`), oddzielnie od landing. Domyślna lokalizacja to EU. Ustaw `BQ_LOCATION` na lokalizację rzeczywistego datasetu.

## Scenariusz demonstracyjny CDC

| Krok | Czynność | Oczekiwany wynik dla klientów |
| --- | --- | --- |
| 1 | Pełne odświeżenie zaraz po inicjalizacji | 2 wiersze z różnymi ID |
| 2 | Wykonanie [03_demo_cdc.sql](sql/03_demo_cdc.sql) | Nowszy `updated_at` klienta ID 1 i nowy klient ID 3 |
| 3 | Ładowanie inkrementacyjne | 2 dopisane wersje, razem 4 wiersze landing i 3 rekordy SCD1 |
| 4 | Ponowne ładowanie inkrementacyjne | 0 nowych wersji |
| 5 | Pełne odświeżenie demonstracyjnego landing | 3 aktualne rekordy, po jednym na ID |

Zapisz logi ładowania, wynik skryptu 03 i zapytanie do landing (`SELECT id, nazwa, updated_at FROM …klienci ORDER BY id, updated_at`). Oczekiwania z tabeli służą do porównania z wynikami uruchomienia. Dla dowodu dwóch wersji w SCD2 wykonaj zmianę w następnym dniu UTC, ponieważ model utrzymuje ostatnią wersję z każdego dnia. Skrypt CDC odpytuje aktualny stan od ostatniego `updated_at`. Kilka zmian rekordu pomiędzy odczytami daje jeden odczytany stan, a fizyczne usunięcia nie generują zdarzeń. Uruchomienia z CLI dla jednego landing należy serializować.

## Modele, materializacje i testy

- Landing to tabele fizyczne. Inkrement dopisuje wersje, a pełne odświeżenie zastępuje tabelę bieżącą migawką.
- Pięć modeli SCD1 to widoki z `row_number()` po kluczu źródłowym i malejącym `updated_at`. Odczyt uwzględnia najnowszy stan landing.
- SCD2 klientów, dostawców i produktów to tabele. Przechowują dzienną historię zmian atrybutów, klucz zastępczy, daty ważności i flagę aktywności. Tabele ograniczają ponowne liczenie okien przy raportowaniu.
- SCD2_uf to widoki dzienne. Rozwijają zamknięte przedziały oraz aktualne wersje do dnia dzisiejszego w UTC.
- Gold to tabele w modelu gwiazdy z jednym wierszem na pozycję zamówienia. Fakt łączy się z wymiarem daty, klienta, produktu i dostawcy. Cena i prowizja są szacowane na podstawie dziennych wersji wymiarów, a dla zamówień sprzed pierwszej zarejestrowanej wersji stosowana jest pierwsza dostępna wersja. Wymiar dat, klucze i wartości liczbowe są przeliczane przy budowie.
- Testy dbt obejmują unikalność i niepustość kluczy, dopuszczalne miasta i statusy, relacje między modelami oraz kompletność i unikalność pozycji w fakcie.

## Dostęp według miasta

Klienci i dostawcy mają własne miasto. Produkty dziedziczą aktualne miasto dostawcy. Zamówienia i pozycje w SCD1 dziedziczą aktualne miasto klienta, a fakt używa miasta z wersji klienta właściwej dla dnia zamówienia. Kalendarz jest wspólny. Landing i modele dbt należą do warstwy technicznej, dostępnej zespołowi ETL.

Po pierwszej budowie dbt wykonaj [04_rls.sql](sql/04_rls.sql) z właściwymi nazwami projektu, datasetów i lokalizacją. Administrator przypisuje konta do miast w `lunchlink_acl.dostep_miasto`. Autoryzuj pięć widoków z `lunchlink_reporting` w `lunchlink_dbt`; autoryzuj cztery filtrowane widoki również w `lunchlink_acl`. Nadaj odbiorcom `BigQuery Data Viewer` na reporting oraz `BigQuery Job User` w projekcie wykonującym zapytania. Nie przyznawaj odbiorcom odczytu warstw technicznych (także przez odziedziczone role) ani prawa edycji widoków. Przetestuj widoczność zalogowanymi kontami z dwoma różnymi miastami i kontem bez przypisania. [Dokumentacja widoków autoryzowanych](https://docs.cloud.google.com/bigquery/docs/create-authorized-views).

## Orkiestracja

GitHub Actions uruchamia landing o 06:00 UTC, a dbt po udanym zakończeniu wszystkich pięciu kroków, jeśli zmienna repozytorium `LUNCHLINK_RUN_DBT` ma wartość `true`. Jeden workflow pozwala zachować zależność między ładowaniem a transformacją i nie uruchamia równocześnie dwóch przebiegów. Alternatywny plan w dbt Cloud to job `LunchLink daily build` w środowisku BigQuery z krokiem `dbt build`, wywoływany API po udanym ładowaniu. Do wdrożenia wystarczy jeden z tych wariantów. [Konfiguracja jobów dbt](https://docs.getdbt.com/docs/deploy/deploy-jobs).
