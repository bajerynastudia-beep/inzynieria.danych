BEGIN;
SELECT id,nazwa,updated_at FROM public.klienci WHERE id=1;
UPDATE public.klienci SET nazwa='TechSoft Plus (test CDC)'
WHERE id=1 AND nazwa='TechSoft Sp. z o.o.'
RETURNING id,nazwa,updated_at;
INSERT INTO public.klienci (nazwa,miasto,adres)
VALUES ('Biuro testowe CDC','Kraków','Adres testowy 1')
RETURNING id,nazwa,miasto,updated_at;
COMMIT;
