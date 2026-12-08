# Reglas de Claude para este proyecto

Reglas generales que el dueño del proyecto usa en todas sus apps. Si este repositorio tiene `DESIGN.md`, `PRODUCT.md` u otra documentación propia, **esas decisiones del proyecto mandan** sobre estas reglas generales.

Las skills de `.claude/skills/` (Supabase, diseño, móvil, animación, verificación) se cargan solas cuando aplican; sus licencias están en `.claude/licenses/`.

## Animaciones y efectos web en mis proyectos

Mis proyectos son apps web para negocios locales en Perú (barberías, salones, veterinarias, etc.) y sus páginas de promoción. Se usan sobre todo en celulares Android de gama media con datos móviles. Las animaciones deben ayudar a vender y a usar la app, no adornar.

### Cómo elegir
- **Pantallas de la app** (paneles, formularios, listas): solo movimiento que responde a una acción (tocar, abrir, confirmar, cargar). Nada que se mueva solo.
- **Landing o página de promoción**: un solo efecto memorable por página, elegido por el negocio; el resto, quieto y sobrio.
- Al proponer un efecto, nómbralo con su término técnico y explica en una línea por qué encaja con ese negocio.
- Antes de animar, pregúntate si quitar el efecto empeora algo. Si no, no lo pongas.

### Vocabulario (qué es y cuándo usarlo)
- **Hero**: la primera pantalla. Muestra lo más característico del negocio, no una plantilla de "título + botón".
- **Navbar / sticky navbar**: menú superior; *sticky* queda fijo al bajar. En móvil, compacto, y mejor si se oculta al bajar y reaparece al subir.
- **Bento grid**: cuadrícula de bloques de distintos tamaños para mostrar varias funciones. En móvil pasa a una columna. Úsalo solo si hay varias cosas comparables que mostrar; si no, parece plantilla SaaS.
- **Scroll reveal**: elementos que aparecen al hacer scroll. Sutil (opacidad y 8–16 px de desplazamiento, 200–400 ms), una sola vez, y no en cada bloque.
- **Stagger**: elementos de una lista que entran uno tras otro. El total debe durar menos de ~0,5 s.
- **Parallax**: capas que se mueven a distinta velocidad. Caro en móvil; con moderación.
- **Image sequence / scroll scrub**: animación cuadro por cuadro controlada por el scroll (estilo páginas de Apple). Es el efecto "nivel 100", pero pesado: frames WebP comprimidos, menos frames en móvil, precarga progresiva e imagen fija de respaldo. Úsalo solo como el efecto estrella de una landing.
- **Microinteracciones**: respuesta de botones, interruptores y confirmaciones. Siempre bienvenidas en la app.
- **Page / view transitions**: transición entre pantallas (View Transitions API), para que se entienda de dónde viene y a dónde va cada vista.

### Reglas técnicas
- Anima solo `transform` y `opacity`; nada que fuerce a recalcular el diseño.
- Respeta `prefers-reduced-motion`: ofrece una versión sin movimiento.
- Pruébalo en un celular real (o emulación móvil) antes de darlo por terminado.

### Qué skills usar (las que estén disponibles en la sesión)
- Dirección visual de una página: `frontend-design`.
- No sé cómo se llama un efecto: `animation-vocabulary`.
- Construir la animación: `animate` (una pieza) o `choreograph` (varias juntas).
- Scroll reveal, pin, scroll scrub o image sequence con GSAP: `gsap-skills:gsap-scrolltrigger`.
- Se traba o va lenta: `animation-performance`. Detalles móviles: `mobile-native`.
- Revisar o recortar lo que ya existe: `review-animations`, `remove-animations`.

### Fuentes de referencia (consúltalas con el navegador al diseñar)
- **land-book.com**: landings reales por tipo de negocio, para comparar estructuras.
- **component.gallery**: el nombre correcto de cada componente, con ejemplos.
- **21st.dev**: componentes de React listos como punto de partida.
- **uiverse.io**: botones, tarjetas y loaders con código.
- **recent.design**: referencias de diseño actuales.

Úsalas como inspiración, no para copiar: adapta todo a la marca del negocio y revisa la licencia antes de reutilizar código.

## Catálogos de servicios y precios

Cuando una app o página muestre servicios (cortes, consultas, planes), y también cuando ofrezca mis propias apps a negocios, cada servicio debe responder sin que el cliente pregunte:
1. **Nombre claro** ("Corte de dama", no "Servicio 1").
2. **Precio** en soles (`S/ 40`), o "desde S/ …" si varía.
3. **Duración y qué incluye** ("45 min · con lavado").

Formato de referencia: **Corte de dama · S/ 40 · 45 min · con lavado**. Si falta un dato real, pídelo; no inventes precios. En el modelo de datos, guarda precio, duración y lo que incluye como campos propios, no dentro de un texto libre.

## Bots de WhatsApp para negocios

Un bot que solo "contesta solo" no basta. Al diseñar o revisar uno, cubre estas 6 piezas (y di cuál falta):
1. **Modelo**: la IA que entiende y redacta. Un modelo rápido y barato para responder; uno mejor solo si hace falta.
2. **Base de conocimiento**: responde con datos reales del negocio (servicios, precios, horarios) desde Supabase. Nunca inventa precios ni disponibilidad; si no sabe, lo dice y deriva.
3. **Visión**: entiende las fotos que manda el cliente (un corte de referencia, un producto).
4. **Seguimiento**: pasadas 24 h desde el último mensaje del cliente, WhatsApp solo permite plantillas aprobadas, que se cobran por mensaje. Úsalas con moderación.
5. **Pase a humano**: deriva al dueño cuando el cliente lo pide, cuando el bot no sabe o después de un tiempo sin resolver. Una marca en la base pausa el bot y avisa al dueño.
6. **CRM**: tabla de contactos con etiquetas y etapa (qué pidió, si cotizó, si compró).

Debajo va el **webhook**: un servidor propio (por ejemplo en Render) que recibe los mensajes de Meta, verifica la firma y responde rápido. Para configurar número, plantillas y webhook usa el conector `whatsapp-business`; confirma conmigo antes de enviar mensajes reales. Al cotizar un bot a un cliente, separa los tres costos recurrentes: la IA por mensaje, las plantillas de WhatsApp por mensaje y el servidor.
