-- ============================================================================
--  POTENTE · Stock en vivo: inicial, diferencias de conteo y su revisión
--  ---------------------------------------------------------------------------
--  Antes, cada conteo volvía a llenar la barra y se perdía contra qué se
--  comparaba. Ahora:
--
--    · inicial  — con cuánto arrancó la feria (solo el administrador). Manda
--                 sobre la primera carga y es la barra llena.
--    · conteo   — ya no llena la barra: es una corrección. La página guarda lo
--                 que decía el sistema en ese momento (esperado) y, si la
--                 diferencia pasa el margen, el motivo en `nota`.
--    · revisión — el administrador marca cada diferencia como 'ok' (cuadra)
--                 u 'observado' (no cuadra). Quién y cuándo, en atendido_*.
--
--  Depende de: 20261217120000_stock_en_vivo.sql
--  Re-aplicable: si se corre dos veces, deja lo mismo.
-- ============================================================================

alter table public.stock_movimientos add column if not exists esperado numeric;
alter table public.stock_movimientos add column if not exists revision text;

alter table public.stock_movimientos drop constraint if exists stock_movimientos_tipo_check;
alter table public.stock_movimientos add constraint stock_movimientos_tipo_check
  check (tipo in ('inicial', 'conteo', 'repo', 'aviso'));

alter table public.stock_movimientos drop constraint if exists stock_movimientos_revision_check;
alter table public.stock_movimientos add constraint stock_movimientos_revision_check
  check (revision is null or revision in ('ok', 'observado'));


create or replace function public.registrar_stock(p_feria uuid, p_movs jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_perfil uuid := auth.uid();
  v_nombre text;
  v_admin  boolean;
  v_hoy    date := (now() at time zone 'America/Lima')::date;
  m        jsonb;
begin
  if v_perfil is null then
    raise exception 'Hay que iniciar sesión.';
  end if;
  select nombre, rol = 'admin' into v_nombre, v_admin from public.perfiles where id = v_perfil and activo;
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
    if coalesce(m->>'tipo', '') not in ('inicial', 'conteo', 'repo', 'aviso') or coalesce(m->>'insumo', '') = '' then
      raise exception 'Movimiento de stock incompleto.';
    end if;
    if m->>'tipo' = 'inicial' and not coalesce(v_admin, false) then
      raise exception 'Solo el administrador fija el stock inicial.';
    end if;
    if m->>'tipo' <> 'aviso' and ((m->>'cantidad') is null or (m->>'cantidad')::numeric < 0) then
      raise exception 'La cantidad no puede ser negativa.';
    end if;
    insert into public.stock_movimientos (feria_id, fecha, tipo, insumo, cantidad, esperado, nota, perfil_id, por_nombre)
    values (p_feria, v_hoy, m->>'tipo', left(m->>'insumo', 40),
            case when m->>'tipo' = 'aviso' then null else (m->>'cantidad')::numeric end,
            case when m->>'tipo' = 'conteo' then nullif(m->>'esperado', '')::numeric end,
            nullif(btrim(left(m->>'nota', 500)), ''), v_perfil, v_nombre);
  end loop;
end;
$$;


-- ----------------------------------------------------------------------------
--  REVISAR UNA DIFERENCIA — solo el administrador.
-- ----------------------------------------------------------------------------
create or replace function public.revisar_ajuste_stock(p_id uuid, p_revision text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.perfiles where id = auth.uid() and activo and rol = 'admin') then
    raise exception 'Solo el administrador revisa las diferencias.';
  end if;
  if p_revision not in ('ok', 'observado') then
    raise exception 'Revisión no reconocida.';
  end if;
  update public.stock_movimientos
     set revision     = p_revision,
         atendido_en  = now(),
         atendido_por = (select nombre from public.perfiles where id = auth.uid())
   where id = p_id and tipo = 'conteo';
  if not found then
    raise exception 'Ese conteo no existe.';
  end if;
end;
$$;

revoke execute on function public.revisar_ajuste_stock(uuid, text) from anon, public;
grant  execute on function public.revisar_ajuste_stock(uuid, text) to authenticated;


-- ----------------------------------------------------------------------------
--  INICIAL DE LA FERIA NAVIDEÑA PLANET — lo que se cargó al abrir, con las
--  salsas corregidas (mayonesa 4, kétchup 4, mostaza 3, ají 4 bolsas).
--  En unidad de uso: unidades, gramos, slices, hojas, ml. Solo se inserta si
--  esa feria todavía no tiene inicial fijado para el insumo.
-- ----------------------------------------------------------------------------
insert into public.stock_movimientos (feria_id, fecha, tipo, insumo, cantidad, por_nombre)
select f.id, (now() at time zone 'America/Lima')::date, 'inicial', v.insumo, v.cantidad, 'Administrador'
  from public.ferias f
  cross join (values
    ('pan', 75), ('hamburguesa', 72), ('salchicha', 100), ('chorizo', 50), ('cheddar', 72),
    ('papas', 15000), ('papas_hilo', 700), ('lechuga', 75), ('tomate', 13), ('mantequilla', 1000),
    ('maracuya', 36000), ('chicha', 36000), ('agua', 42000), ('vaso12', 79), ('vaso9', 71),
    ('mayonesa', 3400), ('ketchup', 3400), ('mostaza', 2550), ('aji', 1600), ('aceite', 18000)
  ) as v(insumo, cantidad)
 where f.nombre ilike '%planet%'
   and not exists (select 1 from public.stock_movimientos s
                    where s.feria_id = f.id and s.tipo = 'inicial' and s.insumo = v.insumo);
