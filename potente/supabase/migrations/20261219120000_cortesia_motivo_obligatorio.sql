-- ============================================================================
--  POTENTE · Toda cortesía lleva motivo (para quién y por qué)
-- ----------------------------------------------------------------------------
--  Caja ya no deja cobrar una cortesía sin nota. Esto hace que la base lo
--  exija también, aunque alguien guarde un pedido por fuera de la página.
--
--  Se revisa al crear una cortesía, al cambiar un pedido a cortesía, al
--  corregirlo (editar_orden) y si alguien le borra la nota. NO se revisa al
--  aprobarla, rechazarla o moverla en cocina: así las cortesías viejas que
--  quedaron sin motivo (antes del 18 dic, 15:19) se pueden seguir aprobando.
--
--  Depende de: 20261218150000_cortesias_aprobacion.sql
--  Se corre a mano en el SQL Editor de Supabase. Se puede correr dos veces.
-- ============================================================================

create or replace function public.cortesia_con_motivo() returns trigger
language plpgsql
as $$
begin
  if new.medio_pago = 'cortesia' and coalesce(btrim(new.nota), '') = '' then
    if tg_op = 'INSERT'
       or old.medio_pago is distinct from 'cortesia'      -- pasó a ser cortesía
       or old.nota is distinct from new.nota              -- le cambiaron o borraron la nota
       or old.editada_en is distinct from new.editada_en  -- la corrigieron en caja
    then
      raise exception 'Toda cortesía lleva motivo: escribe para quién y por qué es la cortesía.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists ordenes_cortesia_motivo on public.ordenes;
create trigger ordenes_cortesia_motivo before insert or update on public.ordenes
  for each row execute function public.cortesia_con_motivo();
