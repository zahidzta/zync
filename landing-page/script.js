(() => {
  'use strict';

  /* ------------------------------------------------------------
   * Internationalization (EN default / ES toggle)
   * ------------------------------------------------------------ */
  const translations = {
    es: {
      'nav.howItWorks': 'Cómo funciona',
      'nav.howToUse': 'Cómo se usa',
      'nav.platforms': 'Plataformas',
      'nav.install': 'Instalar',
      'nav.releases': 'Descargas',
      'hero.badge': '100% Red Local &middot; Sin Nube &middot; Open Source',
      'hero.titleStart': 'Controla tu música entre dispositivos,',
      'hero.titleAccent': 'en privado y en tu red local.',
      'hero.lead': 'Zync es un control remoto multimedia bidireccional hecho con Flutter. Empareja tu PC con Windows, portátil Linux y teléfono Android para controlar Spotify, navegadores, VLC y reproductores nativos mediante WebSockets cifrados — sin servidores en la nube, sin cuentas y sin telemetría.',
      'hero.ctaInstall': 'Descargar Zync',
      'hero.ctaDemo': 'Ver cómo funciona',
      'diagram.eyebrow': 'ARQUITECTURA INTERACTIVA',
      'diagram.title': 'Cómo funciona Zync',
      'diagram.subtitle': 'Cada dispositivo ejecuta su propio servidor WebSocket cifrado y se conecta directamente con los demás en malla completa. Pulsa los controles para ver cómo viajan las órdenes y actualizaciones por tu red local.',
      'diagram.controllerLabel': 'Controlador',
      'diagram.targetLabel': 'Objetivo',
      'diagram.autoDemoOn': 'Auto-Demo: ON',
      'diagram.autoDemoOff': 'Auto-Demo: OFF',
      'diagram.lanBadge': 'Wi-Fi / LAN Local',
      'diagram.lanSub': 'Sin nube &middot; SHA-256 fijado',
      'diagram.legendCmd': 'comando',
      'diagram.legendState': 'difusión de estado',
      'diagram.inspectorLabel': 'Inspector del Protocolo JSON v1',
      'life.1.title': 'Auto-descubrimiento mDNS',
      'life.1.body': 'Los dispositivos anuncian <code>_zync._tcp</code> con el prefijo de su huella TLS en la LAN, o aceptan IP manual.',
      'life.2.title': 'Emparejamiento QR / Código',
      'life.2.body': 'Emparejamiento obligatorio mediante QR o código de 6 dígitos (3 min) fijando la huella SHA-256 del certificado.',
      'life.3.title': 'Malla completa wss://',
      'life.3.body': 'WebSockets cifrados directos en el puerto TCP <code>47832</code> con deduplicación y sincronización solo ante cambios.',
      'life.4.title': 'Puentes nativos del SO',
      'life.4.body': 'GSMTC (Windows), MPRIS2 (Linux) y MediaSession (Android) controlan otras apps filtrando la propia sesión para evitar bucles.',
      'features.eyebrow': 'POR QUÉ ZYNC',
      'features.title': 'Diseñado para simplicidad, rapidez y privacidad',
      'features.1.title': 'Malla bidireccional real',
      'features.1.body': 'Controla el PC desde el celular, el celular desde el PC, PC con PC o celular con celular. Sin servidor central.',
      'features.2.title': 'Control total y carátulas',
      'features.2.body': 'Play, pausa, siguiente, anterior y barra de progreso interactiva con interpolación local, título, artista y carátula.',
      'features.3.title': 'TLS fijado y revocación instantánea',
      'features.3.body': 'Certificados ECDSA P-256 autofirmados verificados por SHA-256. Rechaza órdenes no emparejadas y revoca en un toque.',
      'features.4.title': 'Bandeja nativa y pantalla bloqueada',
      'features.4.body': 'Ventana compacta 390&times;250 (Carrusel o Lista) en escritorio y notificación MediaStyle en Android (Variantes B y C).',
      'usage.eyebrow': 'INICIO RÁPIDO',
      'usage.title': 'Cómo utilizar Zync',
      'usage.subtitle': 'Empareja tus dispositivos en menos de un minuto — sin cuentas, correos ni abrir puertos en el router.',
      'usage.1.title': 'Misma red Wi-Fi / LAN',
      'usage.1.body': 'Asegúrate de que todos los dispositivos estén en la misma red local con el aislamiento de clientes desactivado.',
      'usage.2.title': 'Muestra el QR o código',
      'usage.2.body': 'En cualquier dispositivo (PC o Android), pulsa <strong>Add device</strong> y abre la pestaña <strong>Show my QR / Code</strong>.',
      'usage.3.title': 'Escanea o introduce y confía',
      'usage.3.body': 'Escanea el QR desde Android, o elige el host detectado por mDNS (o IP, puerto <code>47832</code> y código) y confirma su huella SHA-256.',
      'usage.4.title': 'Controla desde cualquier lugar',
      'usage.4.body': 'Los equipos se reconectan solos. Controla desde la bandeja, la app Android o la pantalla bloqueada. Pulsa <strong>X</strong> o <strong>Revoke</strong> para desconectar.',
      'platforms.eyebrow': 'PLATAFORMAS',
      'platforms.title': 'Plataformas disponibles',
      'platforms.subtitle': 'Una sola base de código Flutter conectada a las APIs multimedia nativas de Android, Windows y Linux.',
      'platforms.android.req': 'API 24+ (Android 7.0+)',
      'platforms.windows.req': 'Windows 10 / 11 (x64)',
      'platforms.linux.req': 'x64 con GTK 3 y D-Bus',
      'platforms.labels.adapter': 'Adaptador multimedia',
      'platforms.labels.package': 'Paquetes',
      'platforms.labels.highlights': 'Destacados',
      'platforms.windows.pkg': 'Archivo portable <code>.zip</code>',
      'platforms.android.highlights': 'Lista vertical de dispositivos, escáner QR, notificación persistente (Variante B con barra y flechas, Variante C por dispositivo) y botón <strong>X</strong> para revocar.',
      'platforms.windows.highlights': 'Ventana compacta 390&times;250 (Carrusel y Lista), icono en bandeja al cerrar e inicio automático opcional.',
      'platforms.linux.highlights': 'Compatible con Firefox, Chromium, VLC, Spotify y MPV. Bandeja AppIndicator, ventana compatible con Wayland y carátulas solo locales.',
      'platforms.note': 'macOS e iOS no están soportados actualmente.',
      'install.eyebrow': 'INSTALACIÓN',
      'install.title': 'Cómo instalar Zync',
      'install.subtitle': 'Descarga la última versión desde GitHub Releases y sigue los pasos de tu sistema.',
      'install.copy': 'Copiar',
      'install.copied': '¡Copiado!',
      'install.android.step1': '1. Descarga e instala el APK',
      'install.android.arm64': '<strong>Teléfonos modernos (recomendado):</strong> <code>zync-&lt;version&gt;-android-arm64-v8a.apk</code>',
      'install.android.arm32': '<strong>Equipos antiguos de 32 bits:</strong> <code>zync-&lt;version&gt;-android-armeabi-v7a.apk</code>',
      'install.android.univ': '<strong>Universal:</strong> <code>zync-&lt;version&gt;-android-universal.apk</code>',
      'install.android.unknown': 'Permite <em>Instalar apps desconocidas</em> para tu navegador o explorador de archivos si lo solicita.',
      'install.android.step2': '2. Concede los permisos necesarios',
      'install.android.permNotif': 'Necesario en Android 13+ para la notificación persistente y mantener vivo el nodo en malla.',
      'install.android.permCam': 'Solo se usa para escanear códigos QR de emparejamiento (opcional con código de 6 dígitos).',
      'install.android.permAccess': 'Activa <em>Zync Media Access</em> para que otros dispositivos puedan leer y controlar la música del teléfono.',
      'install.android.permBattery': 'Configura <em>Sin restricciones / No optimizar</em> para que Android Doze no pause la conexión bloqueado.',
      'install.windows.step1': '1. Extrae y ejecuta',
      'install.windows.extract': 'Descarga <code>zync-&lt;version&gt;-windows-x64.zip</code>, extráelo en una carpeta permanente (ej. <code>C:\\Tools\\Zync</code>) y ejecuta <code>zync.exe</code>.',
      'install.windows.smartscreen': '<strong>Nota de SmartScreen:</strong> Como las compilaciones comunitarias no tienen firma EV, pulsa <em>Más información &rarr; Ejecutar de todas formas</em>.',
      'install.windows.step2': '2. Permite los puertos en el firewall (Red privada)',
      'install.windows.fw': 'Permite TCP <code>47832</code> (<code>wss://</code>) y UDP <code>5353</code> (mDNS) en PowerShell (Administrador) si los dispositivos no se conectan:',
      'install.linux.step1': '1. Instala las dependencias',
      'install.linux.step2': '2. Instala el paquete .deb o ejecuta el AppImage',
      'install.linux.gnome': '<strong>Nota para GNOME:</strong> Instala y activa la extensión <em>AppIndicator and KStatusNotifierItem Support</em> (<code>gnome-shell-extension-appindicator</code>) para ver el icono en la bandeja. En Ubuntu 22.04+, si falta <code>libfuse.so.2</code>, instala <code>libfuse2</code> / <code>libfuse2t64</code> o usa <code>--appimage-extract-and-run</code>.',
      'install.linux.step3': '3. Abre los puertos del firewall',
      'install.verifyTitle': 'Verificar hashes (opcional):',
      'install.downloadBtn': 'Ir a GitHub Releases',
      'install.fullGuide': 'Guía completa',
      'footer.tagline': 'Control remoto multimedia bidireccional en red local. Sin nube, sin cuentas, sin telemetría.'
    }
  };

  const defaultEn = {};
  document.querySelectorAll('[data-i18n]').forEach((el) => {
    defaultEn[el.dataset.i18n] = el.innerHTML;
  });

  let currentLang = 'en';

  function applyLanguage(lang) {
    currentLang = lang;
    document.documentElement.lang = lang;
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.dataset.i18n;
      const value = lang === 'es' ? translations.es[key] : defaultEn[key];
      if (value !== undefined) {
        el.innerHTML = value;
      }
    });
    document.querySelectorAll('.lang-option').forEach((opt) => {
      opt.classList.toggle('active', opt.dataset.lang === lang);
    });
    updateAutoDemoButtonLabel();
  }

  document.getElementById('langToggle').addEventListener('click', () => {
    applyLanguage(currentLang === 'en' ? 'es' : 'en');
  });

  /* ------------------------------------------------------------
   * Mobile Navigation Toggle
   * ------------------------------------------------------------ */
  const navToggle = document.getElementById('navToggle');
  const navLinks = document.getElementById('navLinks');
  navToggle.addEventListener('click', () => {
    const isOpen = navLinks.classList.toggle('open');
    navToggle.setAttribute('aria-expanded', String(isOpen));
  });
  navLinks.querySelectorAll('a').forEach((link) => {
    link.addEventListener('click', () => {
      navLinks.classList.remove('open');
      navToggle.setAttribute('aria-expanded', 'false');
    });
  });

  /* ------------------------------------------------------------
   * Installation Tabs & Copy Buttons
   * ------------------------------------------------------------ */
  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const targetTab = btn.dataset.tab;
      document.querySelectorAll('.tab-btn').forEach((b) => {
        const active = b.dataset.tab === targetTab;
        b.classList.toggle('active', active);
        b.setAttribute('aria-selected', String(active));
      });
      document.querySelectorAll('.tab-panel').forEach((panel) => {
        panel.classList.toggle('active', panel.id === `panel-${targetTab}`);
      });
    });
  });

  document.querySelectorAll('.copy-btn').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const code = btn.parentElement.querySelector('code').textContent;
      try {
        await navigator.clipboard.writeText(code);
      } catch {
        const ta = document.createElement('textarea');
        ta.value = code;
        document.body.appendChild(ta);
        ta.select();
        document.execCommand('copy');
        ta.remove();
      }
      const copiedText = currentLang === 'es' ? translations.es['install.copied'] : 'Copied!';
      const copyText = currentLang === 'es' ? translations.es['install.copy'] : 'Copy';
      btn.textContent = copiedText;
      btn.classList.add('copied');
      setTimeout(() => {
        btn.textContent = copyText;
        btn.classList.remove('copied');
      }, 1500);
    });
  });

  /* ------------------------------------------------------------
   * Interactive Full-Mesh LAN Simulation
   * ------------------------------------------------------------ */
  const tracksByDevice = {
    windows: [
      { title: 'Midnight City', artist: 'Spotify Desktop', duration: 240, art: '♪' },
      { title: 'Resonance', artist: 'Spotify Desktop', duration: 212, art: '◈' },
      { title: 'Starlight Drive', artist: 'Chrome Browser', duration: 198, art: '♫' }
    ],
    linux: [
      { title: 'Synthwave Study', artist: 'Firefox Browser', duration: 265, art: '♫' },
      { title: 'Kernel Panic Lofi', artist: 'MPV Player', duration: 184, art: '▣' },
      { title: 'Night Coding Mix', artist: 'VLC Media Player', duration: 295, art: '♪' }
    ],
    android: [
      { title: 'Deep Focus Mix', artist: 'VLC / Media App', duration: 224, art: '▶' },
      { title: 'Commute Podcast #42', artist: 'Pocket Player', duration: 310, art: '◉' },
      { title: 'Rainy Window Beats', artist: 'Spotify Mobile', duration: 190, art: '♪' }
    ]
  };

  const deviceMeta = {
    windows: { id: 'win-a1b2', name: 'Windows PC', x: 210, y: 130 },
    linux: { id: 'lin-c3d4', name: 'Linux Laptop', x: 690, y: 130 },
    android: { id: 'and-e5f6', name: 'Android Phone', x: 450, y: 355 }
  };

  const devicesState = {
    windows: { trackIdx: 0, status: 'playing', position: 42 },
    linux: { trackIdx: 0, status: 'paused', position: 76 },
    android: { trackIdx: 0, status: 'paused', position: 18 }
  };

  let controllerId = 'android';
  let targetId = 'windows';
  let autoDemo = true;
  let demoTimer = null;

  const controllerSelect = document.getElementById('controllerSelect');
  const targetSelect = document.getElementById('targetSelect');
  const autoDemoBtn = document.getElementById('autoDemoBtn');
  const packetLayer = document.getElementById('packetLayer');
  const seekSlider = document.getElementById('seekSlider');
  const timeCurrent = document.getElementById('timeCurrent');
  const timeTotal = document.getElementById('timeTotal');
  const playPauseIcon = document.getElementById('playPauseIcon');
  const wireRoute = document.getElementById('wireRoute');
  const wireJson = document.getElementById('wireJson');

  const PLAY_SVG = '<path d="M8 5v14l11-7z"/>';
  const PAUSE_SVG = '<path d="M6 5h4v14H6zm8 0h4v14h-4z"/>';

  function formatTime(sec) {
    const s = Math.max(0, Math.floor(sec));
    const m = Math.floor(s / 60);
    const rem = String(s % 60).padStart(2, '0');
    return `${m}:${rem}`;
  }

  function getLinkElement(a, b) {
    const pair = [a, b].sort().join('-');
    // Match SVG path ids: windows-linux, windows-android, linux-android
    const map = {
      'linux-windows': 'link-windows-linux',
      'android-windows': 'link-windows-android',
      'android-linux': 'link-linux-android'
    };
    return document.getElementById(map[pair]);
  }

  function animatePacket(fromId, toId, kind) {
    const from = deviceMeta[fromId];
    const to = deviceMeta[toId];
    if (!from || !to || fromId === toId) return;

    const svgNS = 'http://www.w3.org/2000/svg';
    const dot = document.createElementNS(svgNS, 'circle');
    const isCmd = kind === 'cmd';
    dot.setAttribute('r', isCmd ? '6.5' : '5.5');
    dot.setAttribute('fill', isCmd ? '#c084fc' : '#22d3ee');
    dot.setAttribute('filter', isCmd ? 'url(#glowViolet)' : 'url(#glowCyan)');
    dot.setAttribute('cx', String(from.x));
    dot.setAttribute('cy', String(from.y));
    packetLayer.appendChild(dot);

    const link = getLinkElement(fromId, toId);
    const cls = isCmd ? 'active-cmd' : 'active-state';
    if (link) link.classList.add(cls);

    const start = performance.now();
    const duration = isCmd ? 420 : 480;

    function step(now) {
      const t = Math.min(1, (now - start) / duration);
      const eased = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
      dot.setAttribute('cx', String(from.x + (to.x - from.x) * eased));
      dot.setAttribute('cy', String(from.y + (to.y - from.y) * eased));
      if (t < 1) {
        requestAnimationFrame(step);
      } else {
        dot.remove();
        if (link) link.classList.remove(cls);
        const card = document.getElementById(`node-${toId}`);
        if (card) {
          card.classList.remove('pulse-hit');
          void card.offsetWidth;
          card.classList.add('pulse-hit');
        }
      }
    }

    requestAnimationFrame(step);
  }

  function renderInspector(routeText, payloadObj) {
    wireRoute.textContent = routeText;
    wireJson.textContent = JSON.stringify(payloadObj);
  }

  function renderNodes() {
    Object.keys(devicesState).forEach((id) => {
      const st = devicesState[id];
      const track = tracksByDevice[id][st.trackIdx];
      const card = document.getElementById(`node-${id}`);
      const rolePill = document.getElementById(`role-${id}`);
      const statusChip = document.getElementById(`status-${id}`);

      card.classList.toggle('is-controller', id === controllerId);
      card.classList.toggle('is-target', id === targetId);

      rolePill.className = 'role-pill';
      if (id === controllerId) {
        rolePill.textContent = currentLang === 'es' ? 'control' : 'controller';
        rolePill.classList.add('controller');
      } else if (id === targetId) {
        rolePill.textContent = currentLang === 'es' ? 'objetivo' : 'target';
        rolePill.classList.add('target');
      } else {
        rolePill.textContent = '';
      }

      document.getElementById(`art-${id}`).textContent = track.art;
      document.getElementById(`track-${id}`).textContent = track.title;
      document.getElementById(`artist-${id}`).textContent = track.artist;

      statusChip.textContent = st.status.toUpperCase();
      statusChip.className = `state-chip ${st.status}`;

      const pct = Math.min(100, (st.position / track.duration) * 100);
      document.getElementById(`bar-${id}`).style.width = `${pct.toFixed(1)}%`;
    });

    const tState = devicesState[targetId];
    const tTrack = tracksByDevice[targetId][tState.trackIdx];
    seekSlider.max = String(tTrack.duration);
    seekSlider.value = String(Math.floor(tState.position));
    timeCurrent.textContent = formatTime(tState.position);
    timeTotal.textContent = formatTime(tTrack.duration);
    playPauseIcon.innerHTML = tState.status === 'playing' ? PAUSE_SVG : PLAY_SVG;
  }

  function broadcastStateFrom(id) {
    const st = devicesState[id];
    const track = tracksByDevice[id][st.trackIdx];
    Object.keys(deviceMeta).forEach((peerId) => {
      if (peerId !== id) animatePacket(id, peerId, 'state');
    });
    renderInspector(`${deviceMeta[id].name} -> all paired peers (wss:// :47832)`, {
      v: 1,
      type: 'state',
      deviceId: deviceMeta[id].id,
      deviceName: deviceMeta[id].name,
      media: {
        title: track.title,
        artist: track.artist,
        status: st.status,
        positionMs: Math.floor(st.position) * 1000,
        durationMs: track.duration * 1000
      }
    });
  }

  function dispatchCommand(action, extra = {}) {
    const from = controllerId;
    const to = targetId;
    const tState = devicesState[to];
    const tracks = tracksByDevice[to];

    animatePacket(from, to, 'cmd');

    const cmdPayload = {
      v: 1,
      type: 'command',
      action,
      targetDeviceId: deviceMeta[to].id
    };
    if (action === 'seek') {
      cmdPayload.positionMs = Math.floor(extra.position) * 1000;
    }
    renderInspector(`${deviceMeta[from].name} -> ${deviceMeta[to].name} (wss:// :47832)`, cmdPayload);

    setTimeout(() => {
      if (action === 'togglePlayPause') {
        tState.status = tState.status === 'playing' ? 'paused' : 'playing';
      } else if (action === 'next') {
        tState.trackIdx = (tState.trackIdx + 1) % tracks.length;
        tState.position = 0;
        tState.status = 'playing';
      } else if (action === 'previous') {
        tState.trackIdx = (tState.trackIdx - 1 + tracks.length) % tracks.length;
        tState.position = 0;
        tState.status = 'playing';
      } else if (action === 'seek') {
        tState.position = Math.max(0, Math.min(tracks[tState.trackIdx].duration, extra.position));
      }
      renderNodes();
      broadcastStateFrom(to);
    }, 430);
  }

  controllerSelect.addEventListener('change', () => {
    controllerId = controllerSelect.value;
    if (controllerId === targetId) {
      targetId = Object.keys(deviceMeta).find((id) => id !== controllerId);
      targetSelect.value = targetId;
    }
    renderNodes();
  });

  targetSelect.addEventListener('change', () => {
    targetId = targetSelect.value;
    if (targetId === controllerId) {
      controllerId = Object.keys(deviceMeta).find((id) => id !== targetId);
      controllerSelect.value = controllerId;
    }
    renderNodes();
  });

  document.getElementById('btnPlayPause').addEventListener('click', () => dispatchCommand('togglePlayPause'));
  document.getElementById('btnNext').addEventListener('click', () => dispatchCommand('next'));
  document.getElementById('btnPrev').addEventListener('click', () => dispatchCommand('previous'));
  seekSlider.addEventListener('change', () => {
    dispatchCommand('seek', { position: Number(seekSlider.value) });
  });

  function updateAutoDemoButtonLabel() {
    const label = autoDemoBtn.querySelector('[data-i18n]');
    const key = autoDemo ? 'diagram.autoDemoOn' : 'diagram.autoDemoOff';
    label.dataset.i18n = key;
    label.textContent = currentLang === 'es' ? translations.es[key] : (autoDemo ? 'Auto-Demo: ON' : 'Auto-Demo: OFF');
    autoDemoBtn.classList.toggle('active', autoDemo);
  }

  const demoSequence = [
    () => dispatchCommand('next'),
    () => {
      controllerId = 'windows';
      targetId = 'linux';
      controllerSelect.value = controllerId;
      targetSelect.value = targetId;
      renderNodes();
      dispatchCommand('togglePlayPause');
    },
    () => {
      controllerId = 'linux';
      targetId = 'android';
      controllerSelect.value = controllerId;
      targetSelect.value = targetId;
      renderNodes();
      dispatchCommand('next');
    },
    () => {
      controllerId = 'android';
      targetId = 'windows';
      controllerSelect.value = controllerId;
      targetSelect.value = targetId;
      renderNodes();
      dispatchCommand('seek', { position: 98 });
    }
  ];
  let demoStep = 0;

  function startAutoDemo() {
    stopAutoDemo();
    demoTimer = setInterval(() => {
      if (!autoDemo) return;
      demoSequence[demoStep % demoSequence.length]();
      demoStep += 1;
    }, 4200);
  }

  function stopAutoDemo() {
    if (demoTimer) {
      clearInterval(demoTimer);
      demoTimer = null;
    }
  }

  autoDemoBtn.addEventListener('click', () => {
    autoDemo = !autoDemo;
    updateAutoDemoButtonLabel();
    if (autoDemo) startAutoDemo();
    else stopAutoDemo();
  });

  // Client-side progress interpolation (mirrors MediaState.estimatedPositionAt)
  setInterval(() => {
    Object.keys(devicesState).forEach((id) => {
      const st = devicesState[id];
      const dur = tracksByDevice[id][st.trackIdx].duration;
      if (st.status === 'playing') {
        st.position = (st.position + 1) % dur;
      }
    });
    renderNodes();
  }, 1000);

  renderNodes();
  updateAutoDemoButtonLabel();
  startAutoDemo();
})();
