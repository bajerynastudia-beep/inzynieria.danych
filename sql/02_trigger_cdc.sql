begin;
create or replace function public.ustaw_updated_at()
returns trigger language plpgsql as $$
begin
    new.updated_at := clock_timestamp();
    return new;
end;
$$;

do $$
declare tabela text;
begin
    foreach tabela in array array['dostawcy', 'klienci', 'produkty', 'zamowienia', 'pozycje_zamowienia']
    loop
        execute format('drop trigger if exists aktualizuj_updated_at on public.%I', tabela);
        execute format('create trigger aktualizuj_updated_at before insert or update on public.%I
                        for each row execute function public.ustaw_updated_at()', tabela);
        execute format('create index if not exists %I on public.%I (updated_at)',
                       tabela || '_updated_at_idx', tabela);
    end loop;
end;
$$;
commit;
