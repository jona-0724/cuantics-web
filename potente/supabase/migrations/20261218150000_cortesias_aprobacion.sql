-- ============================================================================
--  POTENTE · Las cortesías las aprueba el administrador
--  ---------------------------------------------------------------------------
--  Una cortesía (pedido a S/ 0) que registra alguien del equipo queda
--  'pendiente' hasta que el administrador la aprueba o la rechaza. Si la
--  registra el administrador, nace aprobada. El stock se descuenta igual
--  (la comida salió), pero el cuadre muestra cuáles no están aprobadas.
--
--  Depende de: 20261217180000_cortesias.sql
--  Re-aplicable: si se corre dos veces, deja lo mismo.
-- ============================================================================

alter table public.ordenes add column if not exists cortesia_estado text;
alter table public.ordenes add column if not exists cortesia_por    text;
alter table public.ordenes add column if not exists cortesia_en     timestamptz;

alter table public.ordenes drop constraint if exists ordenes_cortesia_estado_check;
alter table public.ordenes add constraint ordenes_cortesia_estado_check
  check (cortesia_estado is null or cortesia_estado in ('pendiente', 'aprobada', 'rechazada'));

-- Al registrar o cambiar a cortesía: total 0 y, si no la puso el administrador, pendiente.
create or replace function public.cortesia_total_cero() returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin boolean := exists (select 1 from public.perfiles where id = auth.uid() and activo and rol = 'admin');
begin
  if new.medio_pago = 'cortesia' then
    new.total := 0;
    if tg_op = 'INSERT' or old.medio_pago is distinct from 'cortesia' then
      if v_admin then
        new.cortesia_estado := 'aprobada';
        new.cortesia_por    := (select nombre from public.perfiles where id = auth.uid());
        new.cortesia_en     := now();
      else
        new.cortesia_estado := 'pendiente';
        new.cortesia_por    := null;
        new.cortesia_en     := null;
      end if;
    end if;
  else
    new.cortesia_estado := null;
    new.cortesia_por    := null;
    new.cortesia_en     := null;
  end if;
  return new;
end $$;

drop trigger if exists ordenes_cortesia_cero on public.ordenes;
create trigger ordenes_cortesia_cero before insert or update on public.ordenes
  for each row execute function public.cortesia_total_cero();

-- Las cortesías que ya se registraron antes de esta regla quedan por aprobar.
update public.ordenes set cortesia_estado = 'pendiente'
 where medio_pago = 'cortesia' and cortesia_estado is null;


-- ----------------------------------------------------------------------------
--  APROBAR O RECHAZAR — solo el administrador.
-- ----------------------------------------------------------------------------
create or replace function public.aprobar_cortesia(p_orden uuid, p_ok boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.perfiles where id = auth.uid() and activo and rol = 'admin') then
    raise exception 'Solo el administrador aprueba las cortesías.';
  end if;
  update public.ordenes
     set cortesia_estado = case when p_ok then 'aprobada' else 'rechazada' end,
         cortesia_por    = (select nombre from public.perfiles where id = auth.uid()),
         cortesia_en     = now()
   where id = p_orden and medio_pago = 'cortesia';
  if not found then
    raise exception 'Esa cortesía no existe.';
  end if;
end;
$$;

revoke execute on function public.aprobar_cortesia(uuid, boolean) from anon, public;
grant  execute on function public.aprobar_cortesia(uuid, boolean) to authenticated;
