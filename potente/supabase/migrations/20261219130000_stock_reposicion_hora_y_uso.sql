-- ============================================================================
--  POTENTE · Stock: reposición con su hora y uso interno
-- ----------------------------------------------------------------------------
--  · uso   — se sacó un insumo para otra cosa que no es venta ni cortesía
--            (un vaso para las propinas, comida del equipo, algo que se cayó).
--            Descuenta del stock y lleva motivo obligatorio en `nota`.
--  · cuando — el administrador puede anotar una reposición o un uso que se
--            olvidó registrar, con la hora en que pasó de verdad (hasta 10
--            días atrás, nunca en el futuro). Así el conteo que vino después
--            vuelve a cuadrar solo. El resto del equipo registra siempre "ahora".
--
--  Depende de: 20261218120000_stock_cuadre.sql
--  Re-aplicable: si se corre dos veces, deja lo mismo.
-- ============================================================================

alter table public.stock_movimientos drop constraint if exists stock_movimientos_tipo_check;
alter table public.stock_movimientos add constraint stock_movimientos_tipo_check
  check (tipo in ('inicial', 'conteo', 'repo', 'aviso', 'uso'));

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
  v_cuando timestamptz;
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
    if coalesce(m->>'tipo', '') not in ('inicial', 'conteo', 'repo', 'aviso', 'uso') or coalesce(m->>'insumo', '') = '' then
      raise exception 'Movimiento de stock incompleto.';
    end if;
    if m->>'tipo' = 'inicial' and not coalesce(v_admin, false) then
      raise exception 'Solo el administrador fija el stock inicial.';
    end if;
    if m->>'tipo' <> 'aviso' and ((m->>'cantidad') is null or (m->>'cantidad')::numeric < 0) then
      raise exception 'La cantidad no puede ser negativa.';
    end if;
    if m->>'tipo' = 'uso' and coalesce(btrim(m->>'nota'), '') = '' then
      raise exception 'Todo uso interno lleva motivo: escribe para qué se usó.';
    end if;

    -- La hora en que pasó: ahora, salvo que el administrador anote algo olvidado.
    v_cuando := now();
    if coalesce(m->>'cuando', '') <> '' then
      if not coalesce(v_admin, false) then
        raise exception 'Solo el administrador puede anotar algo con otra hora.';
      end if;
      if m->>'tipo' not in ('repo', 'uso') then
        raise exception 'Con otra hora solo se anotan reposiciones o usos.';
      end if;
      v_cuando := (m->>'cuando')::timestamptz;
      if v_cuando > now() + interval '2 minutes' then
        raise exception 'La hora no puede ser en el futuro.';
      end if;
      if v_cuando < now() - interval '10 days' then
        raise exception 'Solo se puede anotar algo de los últimos 10 días.';
      end if;
    end if;

    insert into public.stock_movimientos (feria_id, fecha, tipo, insumo, cantidad, esperado, nota, perfil_id, por_nombre, creado_en)
    values (p_feria, (v_cuando at time zone 'America/Lima')::date, m->>'tipo', left(m->>'insumo', 40),
            case when m->>'tipo' = 'aviso' then null else (m->>'cantidad')::numeric end,
            case when m->>'tipo' = 'conteo' then nullif(m->>'esperado', '')::numeric end,
            nullif(btrim(left(m->>'nota', 500)), ''), v_perfil, v_nombre, v_cuando);
  end loop;
end;
$$;

revoke execute on function public.registrar_stock(uuid, jsonb) from anon, public;
grant  execute on function public.registrar_stock(uuid, jsonb) to authenticated;
