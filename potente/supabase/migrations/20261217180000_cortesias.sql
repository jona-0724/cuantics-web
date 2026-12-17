-- Cortesías: pedidos regalados (jalar gente, almuerzo del equipo).
-- Se registran como un medio de pago más, 'cortesia', con total S/ 0.
-- El stock en vivo las descuenta igual que una venta (la receta no mira el pago).

alter table public.ordenes drop constraint if exists ordenes_medio_pago_check;
alter table public.ordenes add constraint ordenes_medio_pago_check
  check (medio_pago in ('qr','qrpos','tarjeta','efectivo','cortesia'));

create or replace function public.cortesia_total_cero() returns trigger
language plpgsql as $$
begin
  if new.medio_pago = 'cortesia' then new.total := 0; end if;
  return new;
end $$;

drop trigger if exists ordenes_cortesia_cero on public.ordenes;
create trigger ordenes_cortesia_cero before insert or update on public.ordenes
  for each row execute function public.cortesia_total_cero();
