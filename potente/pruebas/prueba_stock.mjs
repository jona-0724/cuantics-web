/* prueba_stock.mjs — el stock en vivo.
   Cada venta descuenta sus insumos según la receta; el equipo carga, repone y
   avisa; caja y cocina ven en rojo lo que se acaba. */
import { banco, abrirNavegador, abrir, entrar, agregar, cobrar } from './ayuda.mjs';

const { problemas, dice, titulo, cerrar } = banco();
const b = await abrirNavegador();
const tarjeta = (p, id) => p.locator('.stk-card[data-ins="' + id + '"]');
const valor = async (p, id) => (await tarjeta(p, id).locator('.sv').textContent()).trim();

/* ============ 1 · LO QUE SE VE ============ */
titulo('el feriante abre el stock de su feria');
let p = await abrir(b, problemas, 'feriante');
await entrar(p, 'FERIA MARCIANA', 'stock');
dice('la pantalla se dibuja', (await p.locator('.wrap.stk').count()) === 1);
dice('una tarjeta por insumo', (await p.locator('.stk-card').count()) >= 15);
// pan: conteo 4 + repo 1 − 3 vendidos (2 combos burger + 1 choripán) = 2
dice('descuenta lo vendido desde el conteo (pan = 2)', await valor(p, 'pan') === '2 u');
dice('con 2 panes el pan está en crítico', (await tarjeta(p, 'pan').getAttribute('data-est')) === 'rojo');
dice('lo que no se cargó dice "sin cargar"', (await tarjeta(p, 'hamburguesa').getAttribute('data-est')) === 'sin');
dice('muestra el aviso pendiente del equipo', /queda 1 paquete/.test(await p.textContent('.stk-avisos')));
dice('arma la tabla para mañana', (await p.locator('.stk-t tbody tr').count()) > 3);

/* ============ 2 · REPONER ============ */
titulo('reponer suma al stock');
await tarjeta(p, 'pan').locator('[data-stkform^="repo:"]').click(); await p.waitForTimeout(300);
await p.fill('[data-stk="pan:p"]', '2'); await p.waitForTimeout(150);
await p.locator('#stkGuardar').click(); await p.waitForTimeout(900);
let env = await p.evaluate(() => window.__D.llamadas.filter(l => l.nombre === 'registrar_stock').pop());
dice('viaja en unidades de uso (2 bolsas = 30 panes)', env && env.args.p_movs[0].cantidad === 30 && env.args.p_movs[0].tipo === 'repo');
dice('el pan sube a 32', await valor(p, 'pan') === '32 u');
dice('y sale del rojo', (await tarjeta(p, 'pan').getAttribute('data-est')) !== 'rojo');

/* ============ 3 · CONTAR EN KILOS ============ */
titulo('un conteo en kilos fija el stock');
await tarjeta(p, 'papas').locator('[data-stkform^="conteo:"]').click(); await p.waitForTimeout(300);
await p.fill('[data-stk="papas:k"]', '5.5'); await p.waitForTimeout(150);
await p.locator('#stkGuardar').click(); await p.waitForTimeout(900);
env = await p.evaluate(() => window.__D.llamadas.filter(l => l.nombre === 'registrar_stock').pop());
dice('5.5 kg viajan como 5500 g', env.args.p_movs[0].cantidad === 5500 && env.args.p_movs[0].tipo === 'conteo');
dice('las papas quedan en 5.5 kg', await valor(p, 'papas') === '5.5 kg');

/* ============ 4 · AVISAR ============ */
titulo('el equipo avisa que algo se acaba');
await p.locator('.stk-top [data-stkform="aviso"]').click(); await p.waitForTimeout(300);
await p.locator('[data-stkchip="vaso12"]').click(); await p.waitForTimeout(200);
await p.fill('#stkNota', 'quedan pocos vasos'); await p.waitForTimeout(150);
await p.locator('#stkGuardar').click(); await p.waitForTimeout(900);
env = await p.evaluate(() => window.__D.llamadas.filter(l => l.nombre === 'registrar_stock').pop());
dice('viaja el aviso con su nota', env.args.p_movs[0].tipo === 'aviso' && env.args.p_movs[0].insumo === 'vaso12' && /vasos/.test(env.args.p_movs[0].nota));
dice('aparece en la lista de avisos', /quedan pocos vasos/.test(await p.textContent('.stk-avisos')));
await p.locator('[data-stkok]').first().click(); await p.waitForTimeout(900);
dice('se puede marcar como atendido',
  await p.evaluate(() => window.__D.stock.some(m => m.tipo === 'aviso' && m.atendido_en)));

/* ============ 5 · VENDER DESCUENTA ============ */
titulo('cobrar en caja descuenta del stock');
await p.locator('#chipRole').click(); await p.waitForTimeout(300);
await p.locator('.role[data-rol="caja"]').click(); await p.waitForTimeout(800);
await agregar(p, 'salchipapa'); await agregar(p, 'salchipapa');
await cobrar(p);
await p.locator('#chipRole').click(); await p.waitForTimeout(300);
await p.locator('.role[data-rol="stock"]').click(); await p.waitForTimeout(1200);
dice('2 salchipapas = 4 salchichas menos (40 → 36)', await valor(p, 'salchicha') === '36 u');
dice('y 760 g de papas menos (5.5 → 4.7 kg)', await valor(p, 'papas') === '4.7 kg');

/* ============ 6 · AVISO EN CAJA ============ */
titulo('caja ve en rojo lo que se acaba');
await tarjeta(p, 'salchicha').locator('[data-stkform^="conteo:"]').click(); await p.waitForTimeout(300);
await p.fill('[data-stk="salchicha:p"]', '0'); await p.fill('[data-stk="salchicha:u"]', '3'); await p.waitForTimeout(150);
await p.locator('#stkGuardar').click(); await p.waitForTimeout(900);
await p.locator('#chipRole').click(); await p.waitForTimeout(300);
await p.locator('.role[data-rol="caja"]').click(); await p.waitForTimeout(1000);
dice('aparece el aviso de stock en caja', /Salchicha/.test((await p.textContent('.stk-alerta')) || ''));
await p.close();

/* ============ 7 · ARRASTRE ============ */
titulo('un día arranca con lo que quedó el anterior');
p = await abrir(b, problemas, 'feriante');
await p.evaluate(() => {
  const D = window.__D, ayer = D.dias(-1), t = h => new Date(Date.now() - h * 3600000).toISOString();
  D.stock.push({ id:"y1", feria_id:"fa", fecha:ayer, tipo:"conteo", insumo:"hamburguesa", cantidad:28, creado_en:t(30), por_nombre:"X" });
  D.ordenes.push({ id:"oy", feria_id:"fa", bloque_id:"b1", numero:90, creado_en:t(26), dia:ayer, medio_pago:"efectivo", estado:"entregado", nota:"", cliente:"Ayer", total:36 });
  D.items.push({ id:"iy", orden_id:"oy", sku:"burger", nombre:"Burger Potente", categoria:"Sándwiches", cantidad:2, precio:18, subtotal:36, opciones:{}, salsas:[], nota:"" });
});
await entrar(p, 'FERIA MARCIANA', 'stock');
// ayer: 28 − 2 burgers × 2 = 24; hoy: − 2 combos burger × 2 = 20
dice('la carne arranca con el cierre de ayer menos lo de hoy (20)', await valor(p, 'hamburguesa') === '20 u');
dice('avisa de dónde viene', /Arrancó con lo que quedó/.test(await p.textContent('.wrap.stk')));
dice('los descartables están en el stock', (await tarjeta(p, 'servilletas').count()) === 1);
await p.close();

/* ============ 8 · YA NO HAY INVENTARIO APARTE ============ */
titulo('la pantalla de inventario de cierre ya no se ofrece');
p = await abrir(b, problemas, 'feriante');
await p.locator('.feriacard', { hasText:'FERIA MARCIANA' }).click(); await p.waitForTimeout(500);
dice('no hay tarjeta de Inventario', (await p.locator('.role[data-rol="inventario"]').count()) === 0);
dice('sí hay tarjeta de Stock en vivo', (await p.locator('.role[data-rol="stock"]').count()) === 1);
await p.close();

/* ============ 9 · ADMINISTRADOR ============ */
titulo('el administrador lo ve en Ventas');
p = await abrir(b, problemas, 'admin', 1200);
await entrar(p, 'FERIA MARCIANA', 'admin');
const ver = p.locator('[data-verferia="fa"]');
if (await ver.count()){ await ver.click(); await p.waitForTimeout(900); }
await p.locator('[data-sub="stock"]').click(); await p.waitForTimeout(1200);
dice('la pestaña Stock en vivo se dibuja', (await p.locator('.stk-card').count()) >= 15);
dice('el administrador también puede reponer', (await p.locator('[data-stkform="repo"]').count()) === 1);
await p.close();

await cerrar(b, 'prueba_stock');
