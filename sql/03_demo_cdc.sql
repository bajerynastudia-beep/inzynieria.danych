-- Uruchomić raz, po pierwszym pełnym ładowaniu przykładowego źródła.
begin;
select id, nazwa, updated_at from klienci where id = 1;
update klienci set nazwa = 'Biuro Przykład Plus' where id = 1
returning id, nazwa, updated_at;
insert into klienci (nazwa, miasto, adres)
values ('Klient testowy CDC', 'Poznań', 'Adres testowy 3')
returning id, nazwa, updated_at;
commit;
