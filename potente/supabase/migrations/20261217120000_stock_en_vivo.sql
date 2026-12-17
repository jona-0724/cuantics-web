-- ============================================================================
--  POTENTE · Stock en vivo de la feria
--  ---------------------------------------------------------------------------
--  Cada venta descuenta sus insumos según la receta (eso lo calcula la página,
--  igual que el desglose de cocina). Aquí solo se guarda lo que la gente hace
--  con las manos:
--
--    · conteo  — "ahora hay tanto": fija el stock de un insumo en ese momento.
--                Se usa al abrir el día (lo que se llevó) y para corregir.
--    · repo    — "llegaron tantos": suma al stock (abastecimiento en el día).
--    · aviso   — "se está acabando X": alerta del equipo para el administrador.
--
--  Las cantidades van en la unidad de uso de la receta (unidades, gramos,
--  slices, ml). La lista de insumos y las recetas viven en la página, como el
--  inventario de cierre: agregar un insumo no necesita tocar la base.
--
--  Es solo anotar: no se borra ni se edita. Un error se corrige con un conteo
--  nuevo, que manda desde ese momento.
--
--  Depende de: 20260914090000_turno_manda.sql (puedo_operar)
--  Re-aplicable: si se corre dos veces, deja lo mismo.
-- ============================================================================

create table if not exists public.stock_movimientos (
  id           uuid primary key default gen_random_uuid(),
  feria_id     uuid not null references public.ferias (id) on delete cascade,
  fecha        date not null,
  tipo         text not null check (tipo in ('conteo', 'repo', 'aviso')),
  insumo       text not null,
  cantidad     numeric,
  nota         text,
  perfil_id    uuid references public.perfiles (id) on delete set null,
  por_nombre   text,
  creado_en    timestamptz not null default now(),
  atendido_en  timestamptz,
  atendido_por text
);

comment on table public.stock_movimientos is
  'Stock en vivo de feria: conteos, reposiciones y avisos. El consumo por ventas lo calcula la página con las recetas.';

create index if not exists stock_mov_por_feria on public.stock_movimientos (feria_id, fecha, creado_en);


-- ----------------------------------------------------------------------------
--  ANOTAR — uno o varios movimientos de una vez (la carga del día va junta).
--  La fecha y la persona las pone la base, no el celular.
-- ----------------------------------------------------------------------------
create or replace function public.registrar_stock(p_feria uuid, p_movs jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_perfil uuid := auth.uid();
  v_nombre text;
  v_hoy    date := (now() at time zone 'America/Lima')::date;
  m        jsonb;
begin
  if v_perfil is null then
    raise exception 'Hay que iniciar sesión.';
  end if;
  select nombre into v_nombre from public.perfiles where id = v_perfil and activo;
  if not found then
    raise exception 'Tu cuenta está desactivada.';
  end if;
  if not public.puedo_operar(p_feria) then
    raise exception 'Hoy no estás asignado a esta feria.';
  end if;
  if p_movs is null or jsonb_typeof(p_movs) <> 'array' or jsonb_array_length(p_movs) > 60 then
    raise exception 'Los movimientos llegaron con un formato que no se reconoce.';
  end if;

  for m in select * from jsonb_array_elements(p_movs) loop
    if coalesce(m->>'tipo', '') not in ('conteo', 'repo', 'aviso') or coalesce(m->>'insumo', '') = '' then
      raise exception 'Movimiento de stock incompleto.';
    end if;
    if m->>'tipo' in ('conteo', 'repo') and ((m->>'cantidad') is null or (m->>'cantidad')::numeric < 0) then
      raise exception 'La cantidad no puede ser negativa.';
    end if;
    insert into public.stock_movimientos (feria_id, fecha, tipo, insumo, cantidad, nota, perfil_id, por_nombre)
    values (p_feria, v_hoy, m->>'tipo', left(m->>'insumo', 40),
            case when m->>'tipo' = 'aviso' then null else (m->>'cantidad')::numeric end,
            nullif(btrim(left(m->>'nota', 500)), ''), v_perfil, v_nombre);
  end loop;
end;
$$;


-- ----------------------------------------------------------------------------
--  ATENDER UN AVISO — lo marca quien repuso (administrador o alguien del turno).
-- ----------------------------------------------------------------------------
create or replace function public.atender_aviso_stock(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_feria uuid;
begin
  select feria_id into v_feria from public.stock_movimientos where id = p_id and tipo = 'aviso';
  if not found then
    raise exception 'Ese aviso no existe.';
  end if;
  if not public.puedo_operar(v_feria) then
    raise exception 'Hoy no estás asignado a esta feria.';
  end if;
  update public.stock_movimientos
     set atendido_en  = now(),
         atendido_por = (select nombre from public.perfiles where id = auth.uid())
   where id = p_id and atendido_en is null;
end;
$$;


-- ----------------------------------------------------------------------------
--  PERMISOS
--  Lee quien puede operar la feria hoy (el equipo del turno y el
--  administrador). No hay montos aquí: solo cantidades de insumos.
--  Escribir, solo por las funciones de arriba.
-- ----------------------------------------------------------------------------
alter table public.stock_movimientos enable row level security;

revoke all on public.stock_movimientos from anon;
grant select on public.stock_movimientos to authenticated;
grant all    on public.stock_movimientos to service_role;

drop policy if exists stock_lectura on public.stock_movimientos;
create policy stock_lectura on public.stock_movimientos
  for select to authenticated
  using (public.puedo_operar(feria_id));

revoke execute on function public.registrar_stock(uuid, jsonb)   from anon, public;
grant  execute on function public.registrar_stock(uuid, jsonb)   to authenticated;
revoke execute on function public.atender_aviso_stock(uuid)      from anon, public;
grant  execute on function public.atender_aviso_stock(uuid)      to authenticated;
