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
3. Tryb wybiera `LOAD_MODE` (`incremental` domyślnie, `full_refresh` do pełnej migawki). W GitHub Actions wybierz tryb w formularzu workflow. Istniejące sekrety mają nazwy `NEON_API_KEY` (łańcuch PostgreSQL) i `GCP_SA_KEY` (klucz konta usługi). Workflow używa projektu i datasetu wpisanego w pliku YAML. Pełne odświeżenie zastępuje tabelę z sufiksem _snapshot i dopisuje brakujące wersje do tabeli historii po kluczu źródłowym i updated_at. Poprzednio usunięte wersje można odzyskać tylko z kopii.
4. Uruchom `dbt build --profiles-dir config`. Profil korzysta z Application Default Credentials i zapisuje modele w `DBT_DATASET` (domyślnie `lunchlink_dbt`), oddzielnie od landing. Domyślna lokalizacja to US. Ustaw `BQ_LOCATION` na lokalizację rzeczywistego datasetu.

## Scenariusz demonstracyjny CDC

| Krok | Czynność | Oczekiwany wynik dla klientów |
| --- | --- | --- |
| 1 | Pełne odświeżenie zaraz po inicjalizacji | 22 wiersze z różnymi ID |
| 2 | Wykonanie [03_demo_cdc.sql](sql/03_demo_cdc.sql) | Nowszy `updated_at` klienta ID 1 i nowy klient ID 23 |
| 3 | Ładowanie inkrementacyjne | 2 dopisane wersje, razem 24 wersje landing i 23 rekordy SCD1 |
| 4 | Ponowne ładowanie inkrementacyjne | 0 nowych wersji |
| 5 | Pełne odświeżenie demonstracyjnego landing | 23 rekordy w klienci_snapshot, 24 wersje w klienci |

Zapisz logi ładowania, wynik skryptu 03 i zapytanie do landing (`SELECT id, nazwa, updated_at FROM …klienci ORDER BY id, updated_at`). Oczekiwania z tabeli służą do porównania z wynikami uruchomienia. Dla dowodu dwóch wersji w SCD2 wykonaj zmianę w następnym dniu w strefie Europe/Warsaw, ponieważ model utrzymuje ostatnią wersję z każdego dnia. Skrypt CDC odpytuje aktualny stan od ostatniego `updated_at`. Kilka zmian rekordu pomiędzy odczytami daje jeden odczytany stan, a fizyczne usunięcia nie generują zdarzeń. Uruchomienia z CLI dla jednego landing należy serializować.

## Modele, materializacje i testy

- Landing to tabele fizyczne. Inkrement dopisuje wersje, a pełne odświeżenie zapisuje osobną migawkę i uzupełnia historię.
- Pięć modeli SCD1 to widoki z `row_number()` po kluczu źródłowym i malejącym `updated_at`. Odczyt uwzględnia najnowszy stan landing.
- SCD2 klientów, dostawców i produktów to tabele. Przechowują dzienną historię zmian atrybutów, klucz zastępczy, daty ważności i flagę aktywności. Tabele ograniczają ponowne liczenie okien przy raportowaniu.
- SCD2_uf to widoki dzienne. Rozwijają zamknięte przedziały oraz aktualne wersje do dnia dzisiejszego w UTC.
- Gold to tabele w modelu gwiazdy z jednym wierszem na pozycję zamówienia. Fakt łączy się z wymiarem daty, klienta, produktu i dostawcy. Cena i prowizja są szacowane na podstawie dziennych wersji wymiarów, a dla zamówień sprzed pierwszej zarejestrowanej wersji stosowana jest pierwsza dostępna wersja. Wymiar dat, klucze i wartości liczbowe są przeliczane przy budowie.
- Testy dbt obejmują unikalność i niepustość kluczy, dopuszczalne miasta i statusy, relacje między modelami oraz kompletność i unikalność pozycji w fakcie.

## Dostęp według miasta

Klienci i dostawcy mają własne miasto. Produkty dziedziczą aktualne miasto dostawcy. Zamówienia i pozycje w SCD1 dziedziczą aktualne miasto klienta, a fakt używa miasta z wersji klienta właściwej dla dnia zamówienia. Kalendarz jest wspólny. Landing i modele dbt należą do warstwy technicznej, dostępnej zespołowi ETL.


Po pierwszym buildzie uruchom sql/04_rls.sql. Jedynym kryterium raportowania jest miasto klienta z faktu. Wymiary udostępniają tylko klucze występujące w widocznych faktach, również dla dostawców z innych miast. Kalendarz jest wspólny. Autoryzuj pięć widoków w zbiorze lunchlink_dbt i widok fakt_sprzedaz w lunchlink_acl. Odbiorcy mają odczyt wyłącznie warstwy reporting i BigQuery Job User w projekcie wykonującym zapytania. Konto testowe z dokładnie jednym przypisaniem do Krakowa może uruchomić sql/05_test_rls.sql. W pustym, wydzielonym środowisku testowym tabelę ACL można utworzyć poleceniem CTAS podanym w raporcie. Nigdy nie zastępuj rzeczywistej listy uprawnień fiksturą testową.

## Odtworzenie danych

sql/01_zrodlo.sql tworzy nową bazę demonstracyjną w jednej transakcji: 20 dostawców, 160 produktów, 22 klientów, 22 zamówienia i 124 pozycje. Zawiera zachowane wpisy źródłowe i deterministyczną rekonstrukcję brakujących danych. Rozkład 44/23/57 jest założeniem generatora; oryginalny eksport historycznej bazy nie jest dostępny. sql/02_trigger_cdc.sql uruchamiaj po imporcie z historycznymi datami. Następnie wykonaj pełne ładowanie, sql/03_demo_cdc.sql i inkrement. Serializuj ładowania do tej samej tabeli. Spóźnione zatwierdzenia, zapisy z cofniętym czasem i fizyczne usunięcia wymagają osobnego mechanizmu (np. CDC z WAL). Blokada SHARE w tym wariancie ogranicza kolizje z transakcjami zapisującymi do tej samej tabeli.

## Orkiestracja

Wersja ze zrzutów: harmonogram GitHub Actions o 06:00 UTC oraz niezależny dbt Cloud o 07:00 UTC. Wersja poprawiona uruchamia jeden job przez API po piątym udanym ładowaniu. Przed przełączeniem dodaj w Actions sekret DBT_CLOUD_TOKEN z prawem wywołania i odczytu runu. Domyślnie działa harmonogram dbt Cloud. Po przygotowaniu tokenu wyłącz harmonogram 07:00 i ustaw zmienną repozytorium DBT_TRIGGER_MODE=api, aby uruchamiać job wyłącznie po ładowaniu. Lokalny krok dbt build i przełącznik LUNCHLINK_RUN_DBT usunięto z workflow. Domyślna gałąź GitHub to main; automatyczny cron zacznie korzystać z poprawki po jej scaleniu do main. Przy wdrożeniu przełącz job dbt na tę samą zatwierdzoną gałąź. Na gałęzi roboczej workflow można wywołać ręcznie. Sprawdź identyfikator runu w logu Actions i status zwrócony przez dbt Cloud. Nie ponawiaj wywołania POST bez sprawdzenia historii runu po awarii sieci.
