/*
  © 2026 Kutimuy. Todos los derechos reservados.
  Prohibida la copia, reproducción o distribución total o parcial de este código, diseño, textos e imágenes sin autorización escrita del titular.
*/
/* Página de venta «Kutimuy cine»: menú que se oculta, barra fija de pedido, película por capítulos con su música,
   placa 3D y escenas al deslizar (GSAP en vendor/gsap-3.13.0). Con «reducir movimiento» todo queda quieto. */
(function () {
  'use strict';
  var $ = function (s, c) { return (c || document).querySelector(s); };
  var $$ = function (s, c) { return Array.prototype.slice.call((c || document).querySelectorAll(s)); };
  var raiz = document.documentElement;

  gsap.registerPlugin(ScrollTrigger, SplitText);
  ScrollTrigger.config({ ignoreMobileResize: true });

  /* Navbar: se oculta al bajar y reaparece al subir */
  var nav = $('#nav'), yPrev = 0;
  addEventListener('scroll', function () {
    var y = scrollY;
    nav.classList.toggle('solida', y > 30);
    nav.classList.toggle('oculta', y > yPrev + 2 && y > 160);
    if (y < yPrev - 2) nav.classList.remove('oculta');
    yPrev = y;
  }, { passive: true });

  /* Barra fija: solo cuando no se ve ningún botón de pedir */
  var barra = $('#barra'), vistos = new Set();
  var io = new IntersectionObserver(function (es) {
    es.forEach(function (e) { e.isIntersecting ? vistos.add(e.target) : vistos.delete(e.target); });
    barra.classList.toggle('visible', vistos.size === 0 && scrollY > innerHeight * .5);
  });
  $$('main .btn-wa, .nav-pedir').forEach(function (b) { io.observe(b); });


  /* Les toca: «Avisar» se vuelve «Avisado» */
  $$('.lt-avisar:not(.hecho)').forEach(function (b) {
    b.addEventListener('click', function () {
      b.classList.add('hecho'); b.disabled = true;
      b.innerHTML = '<i class="fa-solid fa-check"></i> Avisado';
      if (raiz.classList.contains('anim')) gsap.fromTo(b, { scale: .85 }, { scale: 1, duration: .5, ease: 'back.out(3)' });
    });
  });

  /* ---------- Película: el dedo elige el capítulo; cada capítulo se reproduce a velocidad normal, con su música ----------
     Así la imagen y el sonido se ven y se oyen bien aunque la persona deslice muy rápido o muy lento. */
  var video = $('#peli-video'), aviso = $('.peli-sigue'), botonSonido = $('.peli-musica');
  var DESDE = [0, 5.75, 9.35, 12.6, 18.6], HASTA = [5.75, 9.35, 12.6, 18.6, 23.8];  // cortes limpios entre escenas del comercial
  var capitulos = $$('.peli-capitulos li'), barras = $$('.peli-barra b');
  var peliST = null, meta = -1, hasta = 0, entrada = -1, vol = 1, paradoDesde = 0, capActual = 0, bucle = false;
  video.muted = true;
  function capDe(t) { var c = 0; DESDE.forEach(function (d, k) { if (t >= d) c = k; }); return c; }
  function mostrarCapitulo(c, t) {
    barras.forEach(function (b, k) {
      var p = k < c ? 1 : k > c ? 0 : (t - DESDE[k]) / (HASTA[k] - DESDE[k]);
      b.style.transform = 'scaleX(' + Math.min(1, Math.max(0, p)).toFixed(3) + ')';
    });
    if (c === capActual) return;
    var antes = capitulos[capActual]; capActual = c;
    if (raiz.classList.contains('anim')) {
      gsap.to(antes, { autoAlpha: 0, y: -12, duration: .25, overwrite: true });
      gsap.fromTo(capitulos[c], { autoAlpha: 0, y: 16 }, { autoAlpha: 1, y: 0, duration: .45, ease: 'power3.out', overwrite: true });
    } else { gsap.set(antes, { autoAlpha: 0 }); gsap.set(capitulos[c], { autoAlpha: 1 }); }
  }
  function irA(c) {  // la persona deslizó hasta el capítulo c
    if (c === meta) return;
    var actual = capDe(video.currentTime);
    meta = c; hasta = HASTA[c] - .04;
    // el capítulo siguiente sigue de corrido; si retrocede o salta varios, va directo al que está mirando
    if (c !== actual && c !== actual + 1) { video.currentTime = DESDE[c]; entrada = DESDE[c]; }
    if (video.currentTime < hasta) {
      if (video.paused) entrada = video.currentTime;
      var r = video.play(); if (r && r.catch) r.catch(function (e) { if (e && e.name === 'NotAllowedError') video.currentTime = hasta; });  // sin reproducción automática (ahorro de batería): muestra el final del capítulo
    }
    arrancar();
  }
  function arrancar() { if (!bucle) { bucle = true; requestAnimationFrame(paso); } }
  function paso(ahora) {
    var t = video.currentTime, dentro = !!(peliST && peliST.isActive);  // isActive empieza sin definir
    if (!video.paused && t >= hasta) { video.pause(); paradoDesde = ahora; }
    // entra suave y baja antes de cortar; en iPhone el volumen no se puede cambiar y el corte es directo
    vol += (Math.max(0, Math.min(1, (hasta - t) / .5, (t - entrada) / .25)) - vol) * .25;
    if (!video.muted) video.volume = Math.max(0, Math.min(1, vol));
    mostrarCapitulo(capDe(t), t);
    aviso.classList.toggle('visible', dentro && video.paused && meta < DESDE.length - 1 && ahora - paradoDesde > 700);
    if (!dentro && video.paused) { bucle = false; aviso.classList.remove('visible'); return; }
    requestAnimationFrame(paso);
  }
  function marcarSonido() {
    botonSonido.setAttribute('aria-pressed', video.muted ? 'false' : 'true');
    botonSonido.classList.toggle('sonando', !video.muted && !video.paused);
  }
  botonSonido.addEventListener('click', function () {
    video.muted = !video.muted;
    if (!video.muted && video.paused) {  // play() dentro del toque desbloquea el sonido en el celular
      var r = video.play(); if (r && r.then) r.then(function () { if (!(peliST && peliST.isActive) || video.currentTime >= hasta) video.pause(); }, function () {});
    }
    marcarSonido();
  });
  ['play', 'pause', 'volumechange'].forEach(function (e) { video.addEventListener(e, marcarSonido); });
  document.addEventListener('visibilitychange', function () { if (document.hidden) video.pause(); });
  mostrarCapitulo(0, 0);

  /* ---------- Movimiento (solo si no pidieron reducirlo) ---------- */
  var mm = gsap.matchMedia();
  mm.add({ anim: '(prefers-reduced-motion: no-preference)', quieto: '(prefers-reduced-motion: reduce)', ancho: '(min-width: 900px)', fino: '(hover: hover) and (pointer: fine)' }, function (c) {
    var anim = c.conditions.anim, ancho = c.conditions.ancho, fino = c.conditions.fino;
    raiz.classList.toggle('anim', anim);
    raiz.classList.toggle('quieto', !anim);
    gsap.set('.entra', { visibility: 'visible' });
    if (!anim) return;
    var limpiar = [];

    /* Hero: entrada (placa que gira hasta quedar de frente + titular por palabras) */
    var split = SplitText.create('.titulo-hero .l', { type: 'lines,words', mask: 'lines' });
    var t0 = gsap.timeline({ defaults: { ease: 'expo.out' } });
    t0.from('#placa-hero', { rotationY: -540, scale: .35, autoAlpha: 0, duration: 2.1 }, 0)
      .from('.hero .hero-sol', { scale: .3, autoAlpha: 0, duration: 1.8 }, 0)
      .from('.hero .sombra-placa', { scale: .2, autoAlpha: 0, duration: 1.8 }, 0)
      .from('.hero .chip', { y: 14, autoAlpha: 0, duration: .7 }, .05)
      .from(split.words, { yPercent: 115, duration: .95, stagger: .03 }, .12)
      .from(['.bajada', '.hero-precio', '.hero-acciones'], { y: 18, autoAlpha: 0, duration: .8, stagger: .08 }, .5)
      .from('.terrazas', { yPercent: 16, autoAlpha: 0, duration: 1.6, ease: 'power3.out' }, 0)
      .fromTo('.hero .btn-wa .brillo', { xPercent: -120 }, { xPercent: 120, duration: 1, ease: 'power2.inOut' }, 1.5)
      .fromTo('#placa-hero .brillo-placa', { xPercent: -40 }, { xPercent: 40, duration: 1.2, ease: 'power2.inOut' }, 1.2);

    /* Hero al salir: parallax de las terrazas y la placa */
    gsap.to('.terrazas', { yPercent: 12, ease: 'none', scrollTrigger: { trigger: '#hero', start: 'top top', end: 'bottom top', scrub: true } });
    gsap.to('.hero-placa .escena', { y: function () { return innerHeight * .12; }, rotationZ: 10, ease: 'none', scrollTrigger: { trigger: '#hero', start: 'top top', end: 'bottom top', scrub: true, invalidateOnRefresh: true } });

    /* Inclinación con el puntero (solo con mouse) */
    if (fino) {
      [['#hero', '#hero .inclina', '#placa-hero .brillo-placa'], ['#precio', '#inclina-precio', '.precio-placa .brillo-placa']].forEach(function (g) {
        var zona = $(g[0]), inc = $(g[1]);
        var rx = gsap.quickTo(inc, 'rotationX', { duration: .7, ease: 'power3' });
        var ry = gsap.quickTo(inc, 'rotationY', { duration: .7, ease: 'power3' });
        var bx = gsap.quickTo(g[2], 'xPercent', { duration: .7, ease: 'power3' });
        var mover = function (e) { var r = zona.getBoundingClientRect(); var x = (e.clientX - r.left) / r.width - .5, y = (e.clientY - r.top) / r.height - .5; ry(x * 34); rx(-y * 26); bx(x * 70); };
        var salir = function () { rx(0); ry(0); bx(0); };
        zona.addEventListener('pointermove', mover); zona.addEventListener('pointerleave', salir);
        limpiar.push(function () { zona.removeEventListener('pointermove', mover); zona.removeEventListener('pointerleave', salir); });
      });
    }

    /* Película: la escena queda fija y cada tramo del recorrido es un capítulo (efecto estrella) */
    peliST = ScrollTrigger.create({
      trigger: '#peli-escena', start: 'top top', end: function () { return '+=' + Math.round(innerHeight * (ancho ? 3.2 : 2.8)); }, pin: true, invalidateOnRefresh: true,
      onUpdate: function (st) { irA(Math.min(4, Math.floor(st.progress * 5))); },
      onToggle: function (st) { if (st.isActive) irA(Math.min(4, Math.floor(st.progress * 5))); else { video.pause(); meta = -1; } arrancar(); }
    });
    // la película (1,2 MB) se descarga cuando la persona empieza a bajar, no al abrir la página (datos móviles)
    ScrollTrigger.create({ trigger: '#hero', start: 'top+=15% top', once: true, onEnter: function () { video.preload = 'auto'; } });

    /* Giro: la placa da la vuelta y la noche se vuelve día */
    var tg = gsap.timeline({ defaults: { ease: 'none' }, scrollTrigger: { trigger: '#giro', start: 'top top', end: '+=170%', pin: true, scrub: .6 } });
    tg.fromTo('#placa-giro', { rotationY: 0, rotationX: 8 }, { rotationY: 180, rotationX: 0, duration: 1, ease: 'power2.inOut' }, 0)
      .to('#placa-giro', { scale: 1.18, duration: .5, ease: 'sine.out' }, 0)
      .to('#placa-giro', { scale: 1, duration: .5, ease: 'sine.in' }, .5)
      .fromTo('#placa-giro .brillo-placa', { xPercent: -50 }, { xPercent: 50, duration: .5 }, 0)
      .fromTo('.giro-dia', { scale: 0 }, { scale: 6.5, duration: .5, ease: 'power2.in' }, .3)
      .to('.giro-a', { yPercent: -40, autoAlpha: 0, duration: .28 }, .12)
      .fromTo('.giro-b', { yPercent: 40, autoAlpha: 0 }, { yPercent: 0, autoAlpha: 1, duration: .3 }, .58)
      .to('.giro-pie .pa', { autoAlpha: 0, duration: .2 }, .35)
      .to('.giro-pie .pb', { opacity: 1, duration: .2 }, .55)
      .fromTo('.confeti i', { y: 0, rotation: 0, scale: .6 }, { y: function (i) { return -(140 + (i % 4) * 110); }, rotation: function (i) { return (i % 2 ? 1 : -1) * (120 + i * 24); }, scale: 1.1, duration: 1 }, 0);

    /* Salud: teléfono fijo; cada paso cambia de pantalla y reproduce su microinteracción */
    var pantallas = $$('.pant'), pasos = $$('.salud-pasos article'), puntos = $$('.salud-puntos i');
    var micro = [
      gsap.timeline({ paused: true })
        .from('.pant-a .fila', { autoAlpha: 0, x: -16, stagger: .1, duration: .35, ease: 'power2.out' })
        .from(['.pant-a .recordar', '.pant-a .proximas'], { autoAlpha: 0, y: 14, duration: .35, stagger: .1, ease: 'power2.out' }, '-=.15')
        .set('.pant-a .sello', { autoAlpha: 0 }, 0)
        .set('.pant-a .cambia .antes', { autoAlpha: 1 }, 0)
        .set('.pant-a .cambia .despues', { autoAlpha: 0 }, 0)
        .fromTo('.pant-a .noti', { yPercent: -150, autoAlpha: 0 }, { yPercent: 0, autoAlpha: 1, duration: .55, ease: 'back.out(1.4)' }, '+=.15')
        .fromTo('.pant-a .dedo', { scale: 1.7, autoAlpha: 0 }, { scale: 1, autoAlpha: 1, duration: .3, ease: 'power2.out' }, '+=.35')
        .to('.pant-a .dedo', { scale: .8, duration: .1, yoyo: true, repeat: 1 })
        .fromTo('.pant-a .hecho-ok', { autoAlpha: 0 }, { autoAlpha: 1, duration: .2 }, '<')
        .from('.pant-a .hecho-ok i', { scale: 0, duration: .45, ease: 'back.out(3)' }, '<')
        .to('.pant-a .dedo', { autoAlpha: 0, duration: .3 }, '+=.15')
        .to('.pant-a .noti', { yPercent: -150, autoAlpha: 0, duration: .4, ease: 'power2.in' }, '+=.25')
        .to('.pant-a .cambia .antes', { autoAlpha: 0, y: -8, duration: .25 })
        .fromTo('.pant-a .cambia .despues', { autoAlpha: 0, scale: 1.7 }, { autoAlpha: 1, scale: 1, duration: .4, ease: 'back.out(3)' }, '<.1')
        .fromTo('.pant-a .sello', { scale: 2.6, autoAlpha: 0, rotation: -30 }, { scale: 1, autoAlpha: 1, rotation: -12, duration: .3, ease: 'power4.in' }, '+=.15')
        .to('.pant-a .libreta', { x: 3, duration: .05, repeat: 3, yoyo: true, ease: 'none' }),
      gsap.timeline({ paused: true })
        .from('.pant-b .ficha-cab', { autoAlpha: 0, y: -14, duration: .45, ease: 'power3.out' })
        .from('.pant-b .dato', { autoAlpha: 0, y: 20, scale: .95, stagger: .09, duration: .45, ease: 'back.out(1.6)' }, '-=.15')
        .from('.pant-b .dato i', { scale: 0, rotation: -45, stagger: .09, duration: .4, ease: 'back.out(3)' }, '<.12'),
      gsap.timeline({ paused: true })
        .from('.pant-c .pedido', { autoAlpha: 0, y: 22, duration: .5, ease: 'power3.out' })
        .fromTo('.pant-c .dedo', { autoAlpha: 0, scale: 1.7 }, { autoAlpha: 1, scale: 1, duration: .3 }, '+=.35')
        .to('.pant-c .dedo', { scale: .8, duration: .1, yoyo: true, repeat: 1 })
        .fromTo('.pant-c .perilla', { xPercent: 0 }, { xPercent: 98, duration: .3, ease: 'power3.inOut' }, '<.1')
        .fromTo('.pant-c .riel-on', { autoAlpha: 0 }, { autoAlpha: 1, duration: .3 }, '<')
        .to('.pant-c .dedo', { autoAlpha: 0, duration: .25 })
        .from('.pant-c .estado-ok', { autoAlpha: 0, y: 8, duration: .3 }, '<')
        .from('.pant-c .burbuja', { autoAlpha: 0, y: 24, scale: .9, transformOrigin: '0% 100%', stagger: .3, duration: .5, ease: 'back.out(1.8)' }, '+=.2')
    ];
    var paso = 0;
    function ir(n) {
      if (n === paso) return;
      var antes = paso, adelante = n > antes; paso = n;
      gsap.to(pantallas[antes], { xPercent: adelante ? -30 : 30, autoAlpha: 0, duration: .4, ease: 'power2.in', overwrite: true });
      gsap.fromTo(pantallas[n], { xPercent: adelante ? 100 : -100, autoAlpha: 1 }, { xPercent: 0, duration: .55, ease: 'power3.out', overwrite: true });
      gsap.to(pasos[antes], { autoAlpha: 0, y: adelante ? -18 : 18, duration: .3, overwrite: true });
      gsap.fromTo(pasos[n], { autoAlpha: 0, y: adelante ? 18 : -18 }, { autoAlpha: 1, y: 0, duration: .45, delay: .1, ease: 'power3.out', overwrite: true });
      puntos.forEach(function (d, k) { d.classList.toggle('activo', k === n); });
      micro[n].restart(true);
    }
    ScrollTrigger.create({ trigger: '#salud', start: 'top 45%', once: true, onEnter: function () { micro[0].restart(); } });
    ScrollTrigger.create({
      trigger: '#salud', start: 'top top', end: '+=240%', pin: true,
      snap: { snapTo: [0, .5, 1], duration: { min: .25, max: .7 }, delay: .1, ease: 'power2.inOut' },
      onUpdate: function (s) { ir(s.progress < .25 ? 0 : s.progress < .75 ? 1 : 2); }
    });

    /* Reveals sutiles al hacer scroll (una sola vez) */
    gsap.set('.revela', { autoAlpha: 0, y: 14 });
    ScrollTrigger.batch('.revela', { start: 'top 90%', once: true, onEnter: function (els) { gsap.to(els, { autoAlpha: 1, y: 0, duration: .4, stagger: .06, ease: 'power2.out', overwrite: true }); } });
    gsap.set('.b', { autoAlpha: 0, y: 30, scale: .97 });
    ScrollTrigger.batch('.b', { start: 'top 90%', once: true, onEnter: function (els) {
      gsap.to(els, { autoAlpha: 1, y: 0, scale: 1, duration: .6, stagger: .07, ease: 'power3.out', overwrite: true });
      gsap.from($$('.ico', els[0].parentNode).filter(function (x) { return els.indexOf(x.closest('.b')) > -1; }), { scale: 0, rotation: -30, duration: .5, stagger: .07, delay: .15, ease: 'back.out(2.5)' });
    } });
    gsap.from('.afiche', { rotation: 12, y: 60, autoAlpha: 0, duration: 1, ease: 'back.out(1.4)', scrollTrigger: { trigger: '.b-grande', start: 'top 70%', once: true } });

    /* Precio: la placa entra girando, se tacha el precio regular y cae el de lanzamiento */
    var tp = gsap.timeline({ scrollTrigger: { trigger: '#precio', start: 'top 62%', once: true } });
    tp.from('.precio-placa', { rotationY: -260, scale: .5, autoAlpha: 0, duration: 1.6, ease: 'expo.out' })
      .from('.precio-placa-wrap .hero-sol', { scale: .3, autoAlpha: 0, duration: 1.4, ease: 'expo.out' }, 0)
      .from('.p-antes', { autoAlpha: 0, y: 12, duration: .35 }, .2)
      .from('.p-raya', { scaleX: 0, duration: .4, ease: 'power3.inOut' }, .6)
      .from('.p-ahora', { yPercent: -70, scale: 1.5, autoAlpha: 0, duration: .7, ease: 'back.out(2.2)' }, .9)
      .from('.incluye li', { autoAlpha: 0, x: -14, stagger: .08, duration: .4, ease: 'power2.out' }, 1)
      .fromTo('#precio .btn-wa .brillo', { xPercent: -120 }, { xPercent: 120, duration: 1, ease: 'power2.inOut' }, 1.4);

    /* Les toca: la lista entra en cascada */
    gsap.from('.lt', { autoAlpha: 0, x: 24, stagger: .1, duration: .45, ease: 'power3.out', scrollTrigger: { trigger: '.lestoca', start: 'top 75%', once: true } });

    /* Cierre: marquesina ligada al scroll y la placa que se balancea */
    var stCierre = { trigger: '#cierre', start: 'top bottom', end: 'bottom top', scrub: .4 };
    gsap.fromTo('.marq-1', { xPercent: 0 }, { xPercent: -38, ease: 'none', scrollTrigger: stCierre });
    gsap.fromTo('.marq-2', { xPercent: -38 }, { xPercent: 0, ease: 'none', scrollTrigger: Object.assign({}, stCierre) });
    var colgante = $('#colgante');
    var balancear = function (a) { gsap.fromTo(colgante, { rotation: a }, { rotation: 0, duration: 2.8, ease: 'elastic.out(1, .25)', overwrite: true }); };
    ScrollTrigger.create({ trigger: colgante, start: 'top 82%', once: true, onEnter: function () { balancear(30); } });
    var tocar = function () { balancear(18); };
    colgante.addEventListener('click', tocar);
    limpiar.push(function () { colgante.removeEventListener('click', tocar); });

    return function () { peliST = null; video.pause(); limpiar.forEach(function (f) { f(); }); };
  });

  /* Preguntas: la respuesta aparece suave al abrir */
  $$('.faq details').forEach(function (d) {
    d.addEventListener('toggle', function () { if (d.open && raiz.classList.contains('anim')) gsap.from($('p', d), { autoAlpha: 0, y: -6, duration: .3, ease: 'power2.out' }); });
  });

  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { ScrollTrigger.refresh(); });
  addEventListener('load', function () { ScrollTrigger.refresh(); });
})();
