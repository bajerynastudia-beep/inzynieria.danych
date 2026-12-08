-- Wykonać jako konto testowe przypisane wyłącznie do Krakowa.
-- Zbiór referencyjny ma 44 pozycje krakowskie.
CREATE TEMP TABLE wynik AS
SELECT f.zamowienie_id, f.nr_pozycji, f.miasto,
       k.klient_sk, p.produkt_sk, d.dostawca_sk
FROM `inzynieria-danych-513814.lunchlink_reporting.fakt_sprzedaz` f
LEFT JOIN `inzynieria-danych-513814.lunchlink_reporting.dim_klienci` k USING (klient_sk)
LEFT JOIN `inzynieria-danych-513814.lunchlink_reporting.dim_produkty` p USING (produkt_sk)
LEFT JOIN `inzynieria-danych-513814.lunchlink_reporting.dim_dostawcy` d USING (dostawca_sk);
ASSERT (SELECT count(*)=44 AND countif(miasto='Kraków')=44 FROM wynik)
AS 'Niepoprawna liczba pozycji lub miasto';
ASSERT (SELECT countif(klient_sk IS NULL OR produkt_sk IS NULL OR dostawca_sk IS NULL)=0 FROM wynik)
AS 'Widok wymiaru ukrywa wersję potrzebną do raportu';
SELECT miasto,count(*) AS widoczne_pozycje FROM wynik GROUP BY miasto;
