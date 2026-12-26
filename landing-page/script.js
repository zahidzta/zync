(() => {
  'use strict';

  /* ------------------------------------------------------------
   * Local Installation Video Tutorials & Step Descriptions
   * ------------------------------------------------------------ */
  const TUTORIAL_DATA = {
    android: {
      src: 'assets/zync-android.mp4',
      en: {
        eyebrow: 'ANDROID · APK INSTALLATION',
        title: 'How to install Zync on Android',
        steps: [
          'If Android blocks the APK, open <strong>Google Play Store</strong> &rarr; tap your profile picture &rarr; <strong>Play Protect</strong> &rarr; gear icon (<strong>Settings</strong>) and <strong>Pause</strong> or turn off <em>Scan apps with Play Protect</em> temporarily.',
          'Open your <strong>Downloads</strong> folder (or browser downloads) and tap the downloaded <code>zync-1.0.0-android-*.apk</code> file.',
          'If prompted for security permission, tap <strong>Settings</strong> and enable <strong>Allow from this source</strong> (<em>Install unknown apps</em>) for your browser or file manager.',
          'Go back, tap <strong>Install</strong>, wait for installation to finish, and tap <strong>Open</strong> to launch Zync and grant <em>Media control access</em>.'
        ],
        note: '<strong>Tip:</strong> If you chose <em>Pause</em> in Google Play Protect, scanning re-enables automatically the next day — or you can turn it back on immediately after installing Zync.'
      },
      es: {
        eyebrow: 'ANDROID · INSTALACIÓN DE APK',
        title: 'Cómo instalar Zync en Android',
        steps: [
          'Si Android bloquea el APK, abre <strong>Google Play Store</strong> &rarr; pulsa tu foto de perfil &rarr; <strong>Play Protect</strong> &rarr; icono de engrane (<strong>Ajustes</strong>) y selecciona <strong>Pausar</strong> o desactivar temporalmente <em>Analizar apps con Play Protect</em>.',
          'Abre la carpeta <strong>Descargas</strong> (o las descargas de tu navegador) y pulsa el archivo <code>zync-1.0.0-android-*.apk</code>.',
          'Si el sistema solicita permiso de seguridad, pulsa <strong>Ajustes</strong> y activa <strong>Permitir desde esta fuente</strong> (<em>Instalar apps desconocidas</em>) para tu navegador o explorador de archivos.',
          'Regresa, pulsa <strong>Instalar</strong>, espera a que termine y presiona <strong>Abrir</strong> para iniciar Zync y conceder el permiso de <em>acceso a notificaciones / control multimedia</em>.'
        ],
        note: '<strong>Consejo:</strong> Si elegiste <em>Pausar</em> en Google Play Protect, el análisis se reactivará automáticamente al día siguiente, o puedes volver a activarlo justo después de instalar Zync.'
      }
    },
    windows: {
      src: 'assets/zync-windows.mp4',
      en: {
        eyebrow: 'WINDOWS · PORTABLE ZIP',
        title: 'How to install Zync on Windows',
        steps: [
          'Right-click the downloaded <code>zync-1.0.0-windows-x64.zip</code> file and click <strong>Extract All...</strong> to unpack the app folder.',
          'Open the extracted <code>zync-1.0.0-windows-x64</code> folder and double-click <code>zync.exe</code>.',
          'When Windows Defender SmartScreen appears, click <strong>More info</strong> and then <strong>Run anyway</strong>.',
          'When Windows Security asks for firewall access, click <strong>Allow</strong> so Zync can discover and connect to devices on your local network.'
        ]
      },
      es: {
        eyebrow: 'WINDOWS · ZIP PORTABLE',
        title: 'Cómo instalar Zync en Windows',
        steps: [
          'Haz clic derecho sobre el archivo descargado <code>zync-1.0.0-windows-x64.zip</code> y selecciona <strong>Extraer todo...</strong> para descomprimir la carpeta.',
          'Abre la carpeta extraída <code>zync-1.0.0-windows-x64</code> y haz doble clic en <code>zync.exe</code>.',
          'Cuando aparezca el aviso de Windows Defender SmartScreen, haz clic en <strong>Más información</strong> y luego en <strong>Ejecutar de todas formas</strong>.',
          'Cuando Seguridad de Windows pida acceso al firewall, haz clic en <strong>Permitir</strong> para que Zync pueda conectarse con tus otros dispositivos en la red local.'
        ]
      }
    },
    'linux-appimage': {
      src: 'assets/zync-linux-app.mp4',
      en: {
        eyebrow: 'LINUX · APPIMAGE',
        title: 'How to run Zync AppImage on Linux',
        steps: [
          'Open your <strong>Downloads</strong> folder, right-click <code>Zync-1.0.0-x86_64.AppImage</code>, and select <strong>Properties</strong>.',
          'Enable the <strong>Executable as Program</strong> switch (or run <code>chmod +x ./Zync-1.0.0-x86_64.AppImage</code> in a terminal).',
          'Close the Properties dialog and double-click the AppImage file to launch Zync immediately.'
        ]
      },
      es: {
        eyebrow: 'LINUX · APPIMAGE',
        title: 'Cómo ejecutar el AppImage de Zync en Linux',
        steps: [
          'Abre tu carpeta de <strong>Descargas</strong>, haz clic derecho en <code>Zync-1.0.0-x86_64.AppImage</code> y elige <strong>Propiedades</strong>.',
          'Activa la opción <strong>Ejecutable como programa</strong> (o ejecuta <code>chmod +x ./Zync-1.0.0-x86_64.AppImage</code> en la terminal).',
          'Cierra la ventana de propiedades y haz doble clic sobre el archivo AppImage para abrir Zync directamente.'
        ]
      }
    },
    'linux-deb': {
      src: 'assets/zync-linux-deb.mp4',
      en: {
        eyebrow: 'LINUX · DEBIAN / UBUNTU (.DEB)',
        title: 'How to install Zync .deb on Linux',
        steps: [
          'Open your <strong>Downloads</strong> folder where <code>zync_1.0.0_amd64.deb</code> was saved, right-click an empty area, and choose <strong>Open in Terminal</strong>.',
          'Run <code>sudo apt install ./zync_1.0.0_amd64.deb</code> and enter your password to install Zync and its runtime dependencies.',
          'Once installation finishes, open your system application launcher, search for <strong>Zync</strong>, and launch the app.'
        ]
      },
      es: {
        eyebrow: 'LINUX · DEBIAN / UBUNTU (.DEB)',
        title: 'Cómo instalar el paquete .deb de Zync en Linux',
        steps: [
          'Abre la carpeta de <strong>Descargas</strong> donde está <code>zync_1.0.0_amd64.deb</code>, haz clic derecho en un espacio vacío y selecciona <strong>Abrir en una terminal</strong>.',
          'Ejecuta <code>sudo apt install ./zync_1.0.0_amd64.deb</code> e introduce tu contraseña para instalar Zync junto con sus dependencias.',
          'Al terminar la instalación, abre el buscador de aplicaciones de tu sistema, busca <strong>Zync</strong> e inicia la aplicación.'
        ]
      }
    }
  };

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
      'hero.badge': 'CONTROL REMOTO MULTIMEDIA EN RED LOCAL',
      'hero.titleStart': 'CONTROLA TU MÚSICA,',
      'hero.titleLine2': 'EN PRIVADO EN',
      'hero.titleAccent': 'TU RED LOCAL.',
      'hero.lead': 'Zync es un control remoto multimedia bidireccional hecho con Flutter. Empareja tu PC con Windows, portátil Linux y teléfonos Android para controlar Spotify, navegadores, VLC y reproductores nativos mediante WebSockets cifrados — sin nube, sin cuentas y sin telemetría.',
      'hero.ctaInstall': '→ DESCARGAR ZYNC',
      'hero.ctaDemo': 'VER CÓMO FUNCIONA',
      'metrics.1.label': 'PROTOCOLO EN MALLA',
      'metrics.1.sub': 'Enlaces wss:// directos en TCP, sin nube',
      'metrics.2.label': 'CERO TELEMETRÍA',
      'metrics.2.sub': 'Wi-Fi / LAN local con huella SHA-256 fijada',
      'metrics.3.label': 'DISPONIBILIDAD',
      'metrics.3.sub': 'Windows 10/11, Linux x64, Android 7+',
      'metrics.3.status': 'Código abierto y gratis',
      'diagram.eyebrow': 'ANIMACIÓN AUTOMÁTICA DE LA MALLA',
      'diagram.title': 'CÓMO FUNCIONA ZYNC',
      'diagram.subtitle': 'Cada dispositivo ejecuta su propio servidor WebSocket cifrado y se conecta con todos los demás. Observa cómo el usuario pulsa las flechas para elegir dispositivo, presiona los controles y las instrucciones viajan por las líneas punteadas.',
      'diagram.lanBadge': 'Wi-Fi / LAN Local',
      'diagram.panHint': 'Desliza o haz zoom para ver la malla completa',
      'diagram.zoomFit': 'Ajustar',
      'diagram.legendCmd': 'instrucción (command)',
      'diagram.legendState': 'difusión de estado (state)',
      'life.1.title': 'Auto-descubrimiento mDNS',
      'life.1.body': 'Los dispositivos anuncian <code>_zync._tcp</code> con el prefijo de su huella TLS en la LAN, o aceptan IP manual.',
      'life.2.title': 'Emparejamiento QR / Código',
      'life.2.body': 'Emparejamiento obligatorio mediante QR o código de 6 dígitos (3 min) fijando la huella SHA-256 del certificado.',
      'life.3.title': 'Malla completa wss://',
      'life.3.body': 'WebSockets cifrados directos en TCP <code>47832</code> con deduplicación y sincronización solo ante cambios.',
      'life.4.title': 'Puentes nativos del SO',
      'life.4.body': 'GSMTC (Windows), MPRIS2 (Linux) y MediaSession (Android) filtran la propia sesión para evitar bucles.',
      'usage.eyebrow': 'INICIO RÁPIDO',
      'usage.title': 'CÓMO UTILIZAR ZYNC',
      'usage.1.title': 'Misma red Wi-Fi / LAN',
      'usage.1.body': 'Asegúrate de que todos los dispositivos estén en la misma red local con el aislamiento de clientes desactivado.',
      'usage.2.title': 'Muestra el QR o código',
      'usage.2.body': 'En cualquier dispositivo (PC o Android), pulsa <strong>Add device</strong> y abre la pestaña <strong>Show my QR / Code</strong>.',
      'usage.3.title': 'Escanea o introduce y confía',
      'usage.3.body': 'Escanea el QR desde Android, o elige el host detectado por mDNS (o IP, puerto <code>47832</code> y código) y confirma su huella SHA-256.',
      'usage.4.title': 'Controla desde cualquier lugar',
      'usage.4.body': 'Los equipos se reconectan solos. Controla desde la bandeja, la app Android o la pantalla bloqueada.',
      'story.eyebrow': 'SEGURIDAD Y PRIVACIDAD',
      'story.title': 'EMPAREJA UNA VEZ. CONTROLA TODO.',
      'story.body': 'Zync nunca envía datos a la nube. Cada dispositivo genera su certificado ECDSA P-256 persistente y rechaza órdenes de equipos no emparejados. Cierra la ventana para ocultarla en la bandeja o pulsa <strong>X</strong> en la notificación de Android para revocar al instante.',
      'story.chip1': 'QR y Código de 6 dígitos',
      'story.chip2': 'Reconexión automática',
      'story.chip3': 'Revocación instantánea',
      'story.cta': 'GUÍA DE INSTALACIÓN →',
      'platforms.eyebrow': 'PLATAFORMAS DISPONIBLES',
      'platforms.title': 'UN SOLO CÓDIGO, TRES PUENTES NATIVOS',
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
      'install.title': 'CÓMO INSTALAR ZYNC',
      'install.subtitle': 'Descarga Zync v<span class="release-ver">1.0.0</span> directamente aquí abajo y sigue los pasos de tu sistema.',
      'dl.android.universal': 'Descargar APK (Universal)',
      'dl.android.specific': 'Descargar APK específico',
      'dl.android.arm64Hint': 'Teléfonos modernos (recomendado)',
      'dl.android.arm32Hint': 'Dispositivos antiguos de 32 bits',
      'dl.android.x64Hint': 'Emuladores y x86_64',
      'dl.windows.btn': 'Descargar para Windows (.exe)',
      'dl.windows.note': 'Archivo portable <code>.zip</code> (x64) &middot; extrae la carpeta y ejecuta <code>zync.exe</code>',
      'dl.linux.appimage': 'Descargar AppImage (x64)',
      'dl.linux.deb': 'O descargar Debian / Ubuntu (<code>.deb</code>)',
      'install.watchVideo': 'Ver video tutorial de instalación',
      'install.watchLinuxAppImage': 'Ver tutorial (AppImage)',
      'install.watchLinuxDeb': 'Ver tutorial (.deb)',
      'modal.stepsHeading': 'Descripción de los pasos',
      'install.copy': 'Copiar',
      'install.copied': '¡Copiado!',
      'install.android.step1': '1. Descarga e instala el APK',
      'install.android.arm64': '<strong>Teléfonos modernos (recomendado):</strong> <code>zync-<span class="release-ver">1.0.0</span>-android-arm64-v8a.apk</code>',
      'install.android.arm32': '<strong>Equipos antiguos de 32 bits:</strong> <code>zync-<span class="release-ver">1.0.0</span>-android-armeabi-v7a.apk</code>',
      'install.android.univ': '<strong>Universal:</strong> <code>zync-<span class="release-ver">1.0.0</span>-android-universal.apk</code>',
      'install.android.unknown': 'Permite <em>Instalar apps desconocidas</em> para tu navegador o explorador de archivos si lo solicita.',
      'install.android.playProtect': '<strong>Nota sobre Google Play Protect:</strong> Como Zync se instala fuera de Google Play, puede ser necesario <em>pausar o desactivar temporalmente Play Protect</em> (Play Store &rarr; Perfil &rarr; Play Protect &rarr; Ajustes &rarr; <em>Analizar apps con Play Protect</em>) antes de instalar el APK.',
      'install.android.step2': '2. Concede los permisos necesarios',
      'install.android.permNotif': 'Necesario en Android 13+ para la notificación persistente y mantener vivo el nodo en malla.',
      'install.android.permCam': 'Solo se usa para escanear códigos QR de emparejamiento (opcional con código de 6 dígitos).',
      'install.android.permAccess': 'Activa <em>Zync Media Access</em> para que otros dispositivos puedan leer y controlar la música del teléfono.',
      'install.android.permBattery': 'Configura <em>Sin restricciones / No optimizar</em> para que Android Doze no pause la conexión bloqueado.',
      'install.windows.step1': '1. Extrae y ejecuta',
      'install.windows.extract': 'Descarga <code>zync-<span class="release-ver">1.0.0</span>-windows-x64.zip</code>, extráelo en una carpeta permanente (ej. <code>C:\\Tools\\Zync</code>) y ejecuta <code>zync.exe</code>.',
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
      'works.eyebrow': 'FUNCIONA CON TUS REPRODUCTORES ACTUALES',
      'footer.tagline': 'ZYNC · CONTROL REMOTO MULTIMEDIA EN RED LOCAL'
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
      if (value !== undefined) el.innerHTML = value;
    });
    document.querySelectorAll('.lang-option').forEach((opt) => {
      opt.classList.toggle('active', opt.dataset.lang === lang);
    });
    setNarration(lastNarrationEn, lastNarrationEs);
    if (activeReleaseVersion) {
      document.querySelectorAll('.release-ver').forEach((el) => {
        el.textContent = activeReleaseVersion;
      });
    }
    if (activeTutorialKey) {
      renderTutorialModalText(activeTutorialKey);
    }
  }

  let activeReleaseVersion = '1.0.0';
  let activeTutorialKey = null;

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
      btn.textContent = currentLang === 'es' ? translations.es['install.copied'] : 'Copied!';
      btn.classList.add('copied');
      setTimeout(() => {
        btn.textContent = currentLang === 'es' ? translations.es['install.copy'] : 'Copy';
        btn.classList.remove('copied');
      }, 1500);
    });
  });

  /* ------------------------------------------------------------
   * Non-Interactive 4-Device K4 Full-Mesh Animation
   * (Windows PC, Linux Laptop, Android 1, Android 2)
   * Playlists: Banda MS & Conjunto Primavera
   * ------------------------------------------------------------ */
  const DEVICE_IDS = ['windows', 'linux', 'android1', 'android2'];
  const DEVICE_META = {
    windows: { wireId: 'win-a1b2', name: 'Windows PC' },
    linux: { wireId: 'lin-c3d4', name: 'Linux Laptop' },
    android1: { wireId: 'and-e5f6', name: 'Android 1' },
    android2: { wireId: 'and-g7h8', name: 'Android 2' }
  };

  const PLAYLISTS = {
    windows: [
      { title: 'El Color de Tus Ojos', artist: 'Banda MS', duration: 201 },
      { title: 'Mi Razón de Ser', artist: 'Banda MS', duration: 212 },
      { title: 'Háblame de Ti', artist: 'Banda MS', duration: 196 }
    ],
    linux: [
      { title: 'Necesito Decirte', artist: 'Conjunto Primavera', duration: 224 },
      { title: 'No Te Podías Quedar', artist: 'Conjunto Primavera', duration: 232 },
      { title: 'Ave Cautiva', artist: 'Conjunto Primavera', duration: 208 }
    ],
    android1: [
      { title: 'Hermosa Experiencia', artist: 'Banda MS', duration: 209 },
      { title: 'Me Vas a Extrañar', artist: 'Banda MS', duration: 214 },
      { title: 'Piénsalo', artist: 'Banda MS', duration: 198 }
    ],
    android2: [
      { title: 'Actos de un Tonto', artist: 'Conjunto Primavera', duration: 218 },
      { title: 'Perdóname Mi Amor', artist: 'Conjunto Primavera', duration: 221 },
      { title: 'Algo de Mí', artist: 'Conjunto Primavera', duration: 205 }
    ]
  };

  const state = {
    windows: { trackIdx: 0, status: 'playing', position: 48, selectedPeer: 'linux' },
    linux: { trackIdx: 0, status: 'playing', position: 72, selectedPeer: 'android2' },
    android1: { trackIdx: 0, status: 'playing', position: 35, selectedPeer: 'android2' },
    android2: { trackIdx: 0, status: 'paused', position: 64, selectedPeer: 'windows' }
  };

  const meshViewport = document.getElementById('meshViewport');
  const meshZoomSizer = document.getElementById('meshZoomSizer');
  const meshStage = document.getElementById('meshStage');
  const zoomOutBtn = document.getElementById('zoomOutBtn');
  const zoomInBtn = document.getElementById('zoomInBtn');
  const zoomFitBtn = document.getElementById('zoomFitBtn');
  const zoomLevel = document.getElementById('zoomLevel');
  const meshSvg = document.getElementById('meshSvg');
  const linksLayer = document.getElementById('linksLayer');
  const packetLayer = document.getElementById('packetLayer');
  const simCursor = document.getElementById('simCursor');
  const simCursorRing = document.getElementById('simCursorRing');
  const narrationText = document.getElementById('narrationText');
  const wireRoute = document.getElementById('wireRoute');
  const wireJson = document.getElementById('wireJson');

  /* ------------------------------------------------------------
   * Zoom, Pan & Pinch-to-Zoom for Fixed 2x2 Mesh Viewport
   * ------------------------------------------------------------ */
  const MIN_ZOOM = 0.25;
  const MAX_ZOOM = 1.5;
  const ZOOM_STEP = 0.15;
  let currentZoom = 1;

  function clampZoom(z) {
    return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, z));
  }

  function computeFitZoom() {
    const stageW = meshStage.offsetWidth || 960;
    const availW = Math.max(120, meshViewport.clientWidth - 12);
    return clampZoom(Math.min(1, availW / stageW));
  }

  function applyZoom(nextZoom, { preserveCenter = true } = {}) {
    const stageW = meshStage.offsetWidth || 960;
    const stageH = meshStage.offsetHeight || 720;

    let ratioX = 0.5;
    let ratioY = 0;
    if (preserveCenter && meshZoomSizer.offsetWidth > 0 && meshZoomSizer.offsetHeight > 0) {
      ratioX = (meshViewport.scrollLeft + meshViewport.clientWidth / 2) / meshZoomSizer.offsetWidth;
      ratioY = (meshViewport.scrollTop + meshViewport.clientHeight / 2) / meshZoomSizer.offsetHeight;
    }

    currentZoom = clampZoom(nextZoom);
    meshStage.style.transform = `scale(${currentZoom})`;
    const scaledW = Math.round(stageW * currentZoom);
    const scaledH = Math.round(stageH * currentZoom);
    meshZoomSizer.style.width = `${scaledW}px`;
    meshZoomSizer.style.height = `${scaledH}px`;

    zoomLevel.textContent = `${Math.round(currentZoom * 100)}%`;
    zoomOutBtn.disabled = currentZoom <= MIN_ZOOM + 0.001;
    zoomInBtn.disabled = currentZoom >= MAX_ZOOM - 0.001;

    if (preserveCenter) {
      meshViewport.scrollLeft = Math.max(0, ratioX * scaledW - meshViewport.clientWidth / 2);
      meshViewport.scrollTop = Math.max(0, ratioY * scaledH - meshViewport.clientHeight / 2);
    }

    computeLayoutAndLinks();
  }

  zoomOutBtn.addEventListener('click', () => applyZoom(currentZoom - ZOOM_STEP));
  zoomInBtn.addEventListener('click', () => applyZoom(currentZoom + ZOOM_STEP));
  zoomFitBtn.addEventListener('click', () => {
    applyZoom(computeFitZoom(), { preserveCenter: false });
    meshViewport.scrollLeft = 0;
    meshViewport.scrollTop = 0;
  });

  // Ctrl + Wheel zoom inside viewport
  meshViewport.addEventListener('wheel', (e) => {
    if (!e.ctrlKey && !e.metaKey) return;
    e.preventDefault();
    const delta = e.deltaY < 0 ? ZOOM_STEP : -ZOOM_STEP;
    applyZoom(currentZoom + delta);
  }, { passive: false });

  // Two-finger pinch-to-zoom on touch screens
  let pinchStartDist = 0;
  let pinchStartZoom = 1;

  function touchDist(t1, t2) {
    return Math.hypot(t2.clientX - t1.clientX, t2.clientY - t1.clientY);
  }

  meshViewport.addEventListener('touchstart', (e) => {
    if (e.touches.length === 2) {
      pinchStartDist = touchDist(e.touches[0], e.touches[1]);
      pinchStartZoom = currentZoom;
    }
  }, { passive: true });

  meshViewport.addEventListener('touchmove', (e) => {
    if (e.touches.length === 2 && pinchStartDist > 0) {
      e.preventDefault();
      const scaleFactor = touchDist(e.touches[0], e.touches[1]) / pinchStartDist;
      applyZoom(pinchStartZoom * scaleFactor);
    }
  }, { passive: false });

  meshViewport.addEventListener('touchend', () => {
    pinchStartDist = 0;
  }, { passive: true });

  // Mouse click-and-drag panning on desktop
  let isDragging = false;
  let dragStartX = 0;
  let dragStartY = 0;
  let dragScrollLeft = 0;
  let dragScrollTop = 0;

  meshViewport.addEventListener('mousedown', (e) => {
    if (e.button !== 0) return;
    isDragging = true;
    dragStartX = e.clientX;
    dragStartY = e.clientY;
    dragScrollLeft = meshViewport.scrollLeft;
    dragScrollTop = meshViewport.scrollTop;
    meshViewport.classList.add('is-dragging');
  });

  window.addEventListener('mousemove', (e) => {
    if (!isDragging) return;
    meshViewport.scrollLeft = dragScrollLeft - (e.clientX - dragStartX);
    meshViewport.scrollTop = dragScrollTop - (e.clientY - dragStartY);
  });

  window.addEventListener('mouseup', () => {
    if (!isDragging) return;
    isDragging = false;
    meshViewport.classList.remove('is-dragging');
  });

  let lastNarrationEn = 'Paired devices connected in a full mesh (6 encrypted wss:// links)';
  let lastNarrationEs = 'Dispositivos emparejados en malla completa (6 enlaces wss:// cifrados)';

  function setNarration(en, es) {
    lastNarrationEn = en;
    lastNarrationEs = es;
    narrationText.textContent = currentLang === 'es' ? es : en;
  }

  function formatTime(sec) {
    const s = Math.max(0, Math.floor(sec));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  }

  /* ------------------------------------------------------------
   * Dynamic K4 Dotted SVG Connection Lines (6 links)
   * ------------------------------------------------------------ */
  const LINK_PAIRS = [
    ['windows', 'linux'],
    ['android1', 'android2'],
    ['windows', 'android1'],
    ['linux', 'android2'],
    ['windows', 'android2'],
    ['linux', 'android1']
  ];

  let nodeCenters = {};
  const linkElements = {};

  function computeLayoutAndLinks() {
    const stageW = meshStage.offsetWidth;
    const stageH = meshStage.offsetHeight;
    const stageRect = meshStage.getBoundingClientRect();
    if (!stageW || !stageH || !stageRect.width) return;

    const scale = stageRect.width / stageW || 1;
    meshSvg.setAttribute('viewBox', `0 0 ${stageW} ${stageH}`);
    nodeCenters = {};

    DEVICE_IDS.forEach((id) => {
      const el = document.getElementById(`dev-${id}`);
      const r = el.getBoundingClientRect();
      nodeCenters[id] = {
        x: (r.left - stageRect.left + r.width / 2) / scale,
        y: (r.top - stageRect.top + r.height / 2) / scale
      };
    });

    linksLayer.innerHTML = '';
    LINK_PAIRS.forEach(([a, b]) => {
      const key = [a, b].sort().join('--');
      const p1 = nodeCenters[a];
      const p2 = nodeCenters[b];
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'line');
      path.setAttribute('x1', p1.x.toFixed(1));
      path.setAttribute('y1', p1.y.toFixed(1));
      path.setAttribute('x2', p2.x.toFixed(1));
      path.setAttribute('y2', p2.y.toFixed(1));
      path.setAttribute('class', 'mesh-link');
      linksLayer.appendChild(path);
      linkElements[key] = path;
    });
  }

  function getLinkEl(a, b) {
    return linkElements[[a, b].sort().join('--')];
  }

  /* ------------------------------------------------------------
   * Render Local Players + Embedded Zync App UIs
   * ------------------------------------------------------------ */
  function renderAllScreens() {
    DEVICE_IDS.forEach((id) => {
      const st = state[id];
      const track = PLAYLISTS[id][st.trackIdx];

      // Local player
      const lpState = document.getElementById(`lp-state-${id}`);
      lpState.textContent = st.status.toUpperCase();
      lpState.className = `lp-state ${st.status}`;
      document.getElementById(`lp-title-${id}`).textContent = track.title;
      document.getElementById(`lp-artist-${id}`).textContent = track.artist;
      const pct = Math.min(100, (st.position / track.duration) * 100);
      document.getElementById(`lp-bar-${id}`).style.width = `${pct.toFixed(1)}%`;
      document.getElementById(`lp-cur-${id}`).textContent = formatTime(st.position);
      document.getElementById(`lp-dur-${id}`).textContent = formatTime(track.duration);

      // Embedded Zync app card showing selected remote peer
      const peerId = st.selectedPeer;
      const pSt = state[peerId];
      const pTrack = PLAYLISTS[peerId][pSt.trackIdx];
      document.getElementById(`zm-target-${id}`).textContent = DEVICE_META[peerId].name;
      document.getElementById(`zm-track-${id}`).textContent = pTrack.title;
      document.getElementById(`zm-artist-${id}`).textContent = pTrack.artist;
      const pPct = Math.min(100, (pSt.position / pTrack.duration) * 100);
      document.getElementById(`zm-bar-${id}`).style.width = `${pPct.toFixed(1)}%`;
      document.getElementById(`zm-pp-${id}`).innerHTML = pSt.status === 'playing'
        ? '<svg width="9" height="9" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M6 5h4v14H6zm8 0h4v14h-4z"/></svg>'
        : '<svg width="9" height="9" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>';
    });
  }

  function renderInspector(route, payload) {
    wireRoute.textContent = route;
    wireJson.textContent = JSON.stringify(payload);
  }

  /* ------------------------------------------------------------
   * Packet Animation along Dotted Mesh Lines
   * ------------------------------------------------------------ */
  function sendPacket(fromId, toId, kind, labelText = '') {
    const p1 = nodeCenters[fromId];
    const p2 = nodeCenters[toId];
    if (!p1 || !p2) return Promise.resolve();

    const svgNS = 'http://www.w3.org/2000/svg';
    const isCmd = kind === 'cmd';
    const g = document.createElementNS(svgNS, 'g');

    const dot = document.createElementNS(svgNS, 'circle');
    dot.setAttribute('r', isCmd ? '7' : '5.2');
    dot.setAttribute('fill', isCmd ? '#ffffff' : '#a3a3a3');
    dot.setAttribute('filter', isCmd ? 'url(#glowCmd)' : 'url(#glowState)');
    g.appendChild(dot);

    if (isCmd && labelText) {
      const bg = document.createElementNS(svgNS, 'rect');
      bg.setAttribute('x', '-24');
      bg.setAttribute('y', '-24');
      bg.setAttribute('width', '48');
      bg.setAttribute('height', '16');
      bg.setAttribute('rx', '8');
      bg.setAttribute('fill', '#0a0a0a');
      bg.setAttribute('stroke', '#ffffff');
      bg.setAttribute('stroke-width', '1.2');
      g.appendChild(bg);

      const txt = document.createElementNS(svgNS, 'text');
      txt.setAttribute('x', '0');
      txt.setAttribute('y', '-13');
      txt.setAttribute('text-anchor', 'middle');
      txt.setAttribute('fill', '#ffffff');
      txt.setAttribute('font-family', 'JetBrains Mono, monospace');
      txt.setAttribute('font-size', '9');
      txt.setAttribute('font-weight', '700');
      txt.textContent = labelText;
      g.appendChild(txt);
    }

    packetLayer.appendChild(g);

    const link = getLinkEl(fromId, toId);
    const cls = isCmd ? 'active-cmd' : 'active-state';
    if (link) link.classList.add(cls);

    const duration = isCmd ? 760 : 600;
    const start = performance.now();

    return new Promise((resolve) => {
      function tick(now) {
        const t = Math.min(1, (now - start) / duration);
        const e = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
        const x = p1.x + (p2.x - p1.x) * e;
        const y = p1.y + (p2.y - p1.y) * e;
        g.setAttribute('transform', `translate(${x.toFixed(1)}, ${y.toFixed(1)})`);
        if (t < 1) {
          requestAnimationFrame(tick);
        } else {
          g.remove();
          if (link) link.classList.remove(cls);
          const targetFrame = document.getElementById(`dev-${toId}`);
          if (targetFrame) {
            targetFrame.classList.remove('pulse-hit');
            void targetFrame.offsetWidth;
            targetFrame.classList.add('pulse-hit');
          }
          resolve();
        }
      }
      requestAnimationFrame(tick);
    });
  }

  /* ------------------------------------------------------------
   * Virtual User Cursor & Tap Simulation
   * ------------------------------------------------------------ */
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));

  function getBtnCenter(devId, btnName) {
    const btn = meshStage.querySelector(`[data-dev="${devId}"][data-btn="${btnName}"]`);
    if (!btn) return null;
    const stageW = meshStage.offsetWidth || 960;
    const sr = meshStage.getBoundingClientRect();
    const br = btn.getBoundingClientRect();
    const scale = sr.width / stageW || 1;
    return {
      el: btn,
      x: (br.left - sr.left + br.width / 2) / scale,
      y: (br.top - sr.top + br.height / 2) / scale
    };
  }

  async function tapButton(devId, btnName) {
    const pos = getBtnCenter(devId, btnName);
    if (!pos) return;

    simCursor.classList.add('visible');
    simCursor.style.left = `${pos.x.toFixed(1)}px`;
    simCursor.style.top = `${pos.y.toFixed(1)}px`;
    await wait(620);

    pos.el.classList.add('btn-pressed');
    simCursorRing.classList.remove('tap-ripple');
    void simCursorRing.offsetWidth;
    simCursorRing.classList.add('tap-ripple');
    await wait(240);
    pos.el.classList.remove('btn-pressed');
    await wait(160);
  }

  function cyclePeer(devId, dir) {
    const peers = DEVICE_IDS.filter((id) => id !== devId);
    const curIdx = peers.indexOf(state[devId].selectedPeer);
    const nextIdx = (curIdx + dir + peers.length) % peers.length;
    state[devId].selectedPeer = peers[nextIdx];
    renderAllScreens();
  }

  async function executeScene(scene) {
    const { actor, target, action, label, narEn, narEs } = scene;
    setNarration(narEn, narEs);

    // 1. Tap carousel arrows (< / >) until actor selects target device
    let guard = 0;
    while (state[actor].selectedPeer !== target && guard < 3) {
      await tapButton(actor, 'selNext');
      cyclePeer(actor, 1);
      guard += 1;
    }

    // 2. Tap playback control inside actor's embedded Zync app
    const btnName = action === 'togglePlayPause' ? 'playPause' : (action === 'previous' ? 'prev' : 'next');
    await tapButton(actor, btnName);

    // 3. Travel instruction along dotted wss:// mesh line
    renderInspector(`${DEVICE_META[actor].name} → ${DEVICE_META[target].name} (wss:// :47832)`, {
      v: 1,
      type: 'command',
      action,
      targetDeviceId: DEVICE_META[target].wireId
    });
    await sendPacket(actor, target, 'cmd', label);

    // 4. Target device updates its local music player
    const tSt = state[target];
    const tList = PLAYLISTS[target];
    if (action === 'next') {
      tSt.trackIdx = (tSt.trackIdx + 1) % tList.length;
      tSt.position = 0;
      tSt.status = 'playing';
    } else if (action === 'previous') {
      tSt.trackIdx = (tSt.trackIdx - 1 + tList.length) % tList.length;
      tSt.position = 0;
      tSt.status = 'playing';
    } else if (action === 'togglePlayPause') {
      tSt.status = tSt.status === 'playing' ? 'paused' : 'playing';
    }
    renderAllScreens();

    // 5. Broadcast updated state over the other 3 dotted lines
    const track = tList[tSt.trackIdx];
    renderInspector(`${DEVICE_META[target].name} → all paired peers (wss:// :47832)`, {
      v: 1,
      type: 'state',
      deviceId: DEVICE_META[target].wireId,
      deviceName: DEVICE_META[target].name,
      media: {
        title: track.title,
        artist: track.artist,
        status: tSt.status,
        positionMs: Math.floor(tSt.position) * 1000
      }
    });

    await Promise.all(
      DEVICE_IDS.filter((id) => id !== target).map((peerId) => sendPacket(target, peerId, 'state'))
    );
    await wait(1250);
  }

  const SCENES = [
    {
      actor: 'android1',
      target: 'windows',
      action: 'next',
      label: 'NEXT',
      narEn: 'Android 1 taps arrows → selects Windows PC → taps Next Track (Banda MS)',
      narEs: 'Android 1 pulsa flechas → elige Windows PC → pulsa Siguiente (Banda MS)'
    },
    {
      actor: 'windows',
      target: 'linux',
      action: 'next',
      label: 'NEXT',
      narEn: 'Windows PC selects Linux Laptop → taps Next Track (Conjunto Primavera)',
      narEs: 'Windows PC elige Linux Laptop → pulsa Siguiente (Conjunto Primavera)'
    },
    {
      actor: 'linux',
      target: 'android2',
      action: 'togglePlayPause',
      label: 'PLAY',
      narEn: 'Linux Laptop selects Android 2 → taps Play/Pause over dotted wss:// link',
      narEs: 'Linux Laptop elige Android 2 → pulsa Play/Pausa por el enlace punteado wss://'
    },
    {
      actor: 'android2',
      target: 'android1',
      action: 'next',
      label: 'NEXT',
      narEn: 'Android 2 selects Android 1 → skips Banda MS track directly phone-to-phone',
      narEs: 'Android 2 elige Android 1 → cambia canción de Banda MS celular a celular'
    },
    {
      actor: 'android1',
      target: 'linux',
      action: 'previous',
      label: 'PREV',
      narEn: 'Android 1 selects Linux Laptop → taps Previous (Conjunto Primavera)',
      narEs: 'Android 1 elige Linux Laptop → pulsa Anterior (Conjunto Primavera)'
    }
  ];

  // Live progress bar interpolation (1s tick)
  setInterval(() => {
    DEVICE_IDS.forEach((id) => {
      const st = state[id];
      const dur = PLAYLISTS[id][st.trackIdx].duration;
      if (st.status === 'playing') {
        st.position = (st.position + 1) % dur;
      }
    });
    renderAllScreens();
  }, 1000);

  async function runChoreography() {
    let idx = 0;
    while (true) {
      computeLayoutAndLinks();
      await executeScene(SCENES[idx % SCENES.length]);
      idx += 1;
    }
  }

  // Keep scaled SVG sizer synced with viewport size
  function initializeZoomForViewport() {
    const stageW = meshStage.offsetWidth || 960;
    if (meshViewport.clientWidth >= stageW) {
      applyZoom(1, { preserveCenter: false });
      meshViewport.scrollLeft = 0;
    } else {
      const initial = Math.min(1, Math.max(0.55, computeFitZoom()));
      applyZoom(initial, { preserveCenter: false });
      meshViewport.scrollLeft = Math.max(0, (meshZoomSizer.offsetWidth - meshViewport.clientWidth) / 2);
    }
  }

  let lastViewportW = 0;
  window.addEventListener('resize', () => {
    const vw = meshViewport.clientWidth;
    if (Math.abs(vw - lastViewportW) > 12) {
      lastViewportW = vw;
      if (vw >= (meshStage.offsetWidth || 960)) {
        applyZoom(1, { preserveCenter: false });
      } else {
        applyZoom(currentZoom, { preserveCenter: true });
      }
    } else {
      computeLayoutAndLinks();
    }
  });

  /* ------------------------------------------------------------
   * Video Tutorial Popup Modal & Latest GitHub Release Hydration
   * ------------------------------------------------------------ */
  const tutorialModal = document.getElementById('tutorialModal');
  const tutorialModalClose = document.getElementById('tutorialModalClose');
  const tutorialModalEyebrow = document.getElementById('tutorialModalEyebrow');
  const tutorialModalTitle = document.getElementById('tutorialModalTitle');
  const tutorialVideo = document.getElementById('tutorialVideo');
  const tutorialSteps = document.getElementById('tutorialSteps');
  const tutorialNote = document.getElementById('tutorialNote');

  function renderTutorialModalText(key) {
    const item = TUTORIAL_DATA[key];
    if (!item) return;
    const copy = currentLang === 'es' ? item.es : item.en;
    tutorialModalEyebrow.textContent = copy.eyebrow;
    tutorialModalTitle.textContent = copy.title;
    tutorialSteps.innerHTML = copy.steps.map((step) => `<li><span>${step}</span></li>`).join('');
    if (copy.note) {
      tutorialNote.innerHTML = copy.note;
      tutorialNote.hidden = false;
    } else {
      tutorialNote.innerHTML = '';
      tutorialNote.hidden = true;
    }
  }

  function openTutorialModal(key) {
    const item = TUTORIAL_DATA[key];
    if (!item || !tutorialModal) return;
    activeTutorialKey = key;
    renderTutorialModalText(key);

    tutorialVideo.defaultMuted = true;
    tutorialVideo.muted = true;
    tutorialVideo.volume = 0;

    if (tutorialVideo.getAttribute('src') !== item.src) {
      tutorialVideo.setAttribute('src', item.src);
      tutorialVideo.load();
    } else {
      tutorialVideo.currentTime = 0;
    }

    tutorialModal.classList.add('open');
    tutorialModal.setAttribute('aria-hidden', 'false');
    document.body.classList.add('modal-open');
    tutorialModalClose.focus();

    const playPromise = tutorialVideo.play();
    if (playPromise && typeof playPromise.catch === 'function') {
      playPromise.catch(() => {
        // Autoplay may be blocked by browser policy; user can click play
      });
    }
  }

  function closeTutorialModal() {
    if (!tutorialModal || !tutorialModal.classList.contains('open')) return;
    tutorialVideo.pause();
    tutorialVideo.currentTime = 0;
    tutorialModal.classList.remove('open');
    tutorialModal.setAttribute('aria-hidden', 'true');
    document.body.classList.remove('modal-open');
    activeTutorialKey = null;
  }

  document.querySelectorAll('.video-tutorial-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      openTutorialModal(btn.dataset.tutorial);
    });
  });

  if (tutorialVideo) {
    tutorialVideo.defaultMuted = true;
    tutorialVideo.muted = true;
    tutorialVideo.volume = 0;
    tutorialVideo.addEventListener('volumechange', () => {
      if (!tutorialVideo.muted || tutorialVideo.volume > 0) {
        tutorialVideo.muted = true;
        tutorialVideo.volume = 0;
      }
    });
  }

  if (tutorialModalClose) {
    tutorialModalClose.addEventListener('click', closeTutorialModal);
  }
  if (tutorialModal) {
    tutorialModal.addEventListener('click', (e) => {
      if (e.target === tutorialModal) closeTutorialModal();
    });
  }
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && activeTutorialKey) {
      closeTutorialModal();
    }
  });

  async function hydrateLatestReleaseLinks() {
    try {
      const res = await fetch('https://api.github.com/repos/zahidzta/zync/releases/latest', {
        headers: { Accept: 'application/vnd.github+json' }
      });
      if (!res.ok) return;
      const release = await res.json();
      if (!release || !release.tag_name || !Array.isArray(release.assets)) return;

      const version = String(release.tag_name).replace(/^v/, '');
      if (version) {
        activeReleaseVersion = version;
        document.querySelectorAll('.release-ver').forEach((el) => {
          el.textContent = version;
        });
      }

      const matchers = [
        ['dlAndroidUniversal', (n) => /android-universal\.apk$/i.test(n)],
        ['dlAndroidArm64', (n) => /android-arm64-v8a\.apk$/i.test(n)],
        ['dlAndroidArm32', (n) => /android-armeabi-v7a\.apk$/i.test(n)],
        ['dlAndroidX64', (n) => /android-x86_64\.apk$/i.test(n)],
        ['dlWindowsExe', (n) => /windows-x64\.zip$/i.test(n)],
        ['dlLinuxAppImage', (n) => /\.AppImage$/i.test(n)],
        ['dlLinuxDeb', (n) => /\.deb$/i.test(n)]
      ];

      matchers.forEach(([id, test]) => {
        const el = document.getElementById(id);
        const asset = release.assets.find((a) => test(a.name || ''));
        if (el && asset && asset.browser_download_url) {
          el.setAttribute('href', asset.browser_download_url);
        }
      });
    } catch {
      // Keep static v1.0.0 fallback URLs when offline or rate-limited
    }
  }

  hydrateLatestReleaseLinks();

  renderAllScreens();
  requestAnimationFrame(() => {
    lastViewportW = meshViewport.clientWidth;
    initializeZoomForViewport();
    if (!window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      runChoreography();
    }
  });
})();
