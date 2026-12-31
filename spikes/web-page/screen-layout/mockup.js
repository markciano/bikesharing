// Draws the mock-up: greyscale base map, the stations at three distances (s024 D3), the station card (D4)
// and the chart of the fleet's use (D2).
// Inputs: styles.js and ../data/latest-station-count.json.
// Output: the page. The chart's data is invented: the daily file is not published yet.
const S = window.STYLE;
const isPhone = innerWidth < 800;
const $ = (id) => document.getElementById(id);
const { bicing: BICING, ambici: AMBICI } = S.systems;

// --- Style variables for the CSS ---
const vars = { font: `"${S.font}"`, land: S.map.land, ...S.ui, bicing: BICING.solid, ambici: AMBICI.solid, off: S.off };
for (const [key, value] of Object.entries(vars)) document.documentElement.style.setProperty(`--${key}`, value);

// e.g. "21:45h"
const localTime = (iso) => `${new Intl.DateTimeFormat('es-ES', { timeZone: 'Europe/Madrid', hour: '2-digit', minute: '2-digit' }).format(new Date(iso))}h`;
// e.g. "miércoles 30-12-2026, 21:45h"
function localDayAndTime(iso) {
  const parts = new Intl.DateTimeFormat('es-ES', { timeZone: 'Europe/Madrid', weekday: 'long', day: '2-digit', month: '2-digit', year: 'numeric' }).formatToParts(new Date(iso));
  const get = (type) => parts.find((p) => p.type === type).value;
  return `${get('weekday')} ${get('day')}-${get('month')}-${get('year')}, ${localTime(iso)}`;
}

// --- Base map: OpenFreeMap's Positron, repainted in this style's greys and with few labels ---
// A text size of the base map, by a factor. It is a number, or a list of sizes by zoom in either of the map's formats
function scaled(size = 16, factor) {
  const by = (v) => (typeof v === 'number' ? v * factor : ['*', factor, v]);
  if (typeof size === 'number') return size * factor;
  if (size.stops) return { ...size, stops: size.stops.map(([zoom, v]) => [zoom, by(v)]) };
  const first = { interpolate: 4, step: 2 }[size[0]]; // where the sizes start; from there, every other item is one
  return first ? size.map((v, i) => (i >= first && i % 2 === 0 ? by(v) : v)) : by(size);
}
function repaint(style) {
  const m = S.map;
  const dropped = /shield|country|state|airport|highway-name-path|boundary|ne2/;
  style.layers = style.layers.filter((l) => !dropped.test(l.id) && l.source !== 'ne2_shaded');
  for (const l of style.layers) {
    const paint = (l.paint ||= {});
    if (l.type === 'background') paint['background-color'] = m.land;
    else if (l.type === 'symbol') {
      paint['text-color'] = m.label;
      paint['text-halo-color'] = m.land;
      if (l.layout?.['text-font']) l.layout['text-font'] = l.layout['text-font'].map((name) => name.replace('Noto Sans', S.font));
      if (/highway-name/.test(l.id)) { // quieter than the other names
        paint['text-color'] = m.street;
        l.layout['text-size'] = scaled(l.layout['text-size'], m.streetSize);
      }
      if (l.id === 'highway-name-minor') l.minzoom = 15;
    } else if (l.type === 'fill') {
      paint['fill-color'] = l.id === 'water' ? m.water
        : /park|wood/.test(l.id) ? m.park
        : /building|aeroway/.test(l.id) ? m.building : m.land;
      delete paint['fill-outline-color'];
    } else if (l.type === 'line') {
      paint['line-color'] = l.id === 'waterway' ? m.water
        : /dashline/.test(l.id) ? m.land
        : /railway/.test(l.id) ? m.rail
        : /casing/.test(l.id) ? m.casing
        : /path|minor/.test(l.id) ? m.minor : m.road;
    }
  }
  delete style.sources.ne2_shaded;
  style.glyphs = 'page-font://{fontstack}/{range}'; // drawn by glyphs.js
  return style;
}

// The base map's tiles do not tell who runs a station, so the FGC ones are listed by their name in the tiles.
// The first group is tagged as metro there, and the rest as train.
const FGC = [
  'Almeda', 'Avinguda Tibidabo', 'Barcelona-Plaça Catalunya', 'Barcelona-Plaça Espanya', 'Cornellà Riera', 'Gornal',
  'Gràcia', 'Ildefons Cerdà', 'La Bonanova', 'Les Tres Torres', 'Magòria-La Campana', 'Molí Nou | Ciutat Cooperativa',
  'Muntaner', 'Pàdua', 'Plaça Molina', 'Provença', 'Reina Elisenda', 'Sant Boi', 'Sant Gervasi', 'Sant Josep', 'Sarrià',
  'el Putxet',
  'Abrera', 'Baixador de Vallvidrera', 'Bellaterra', 'Can Feu | Gràcia', 'Can Ros', 'Carretera de les Aigües',
  'Colònia Güell', 'Hospital General', 'La Creu Alta', 'La Floresta', 'Les Fonts', 'Les Planes',
  'Martorell - Vila | Castellbisbal', 'Martorell Enllaç', 'Mira-sol', 'Olesa de Montserrat', 'Pallejà',
  'Gelida Inferior', 'Gelida Superior', 'Peu del Funicular', 'Quatre Camins', 'Rubí Centre', 'Sabadell Parc del Nord',
  'Sabadell Plaça Major', 'Sant Andreu de la Barca', 'Sant Cugat Centre', 'Sant Esteve Sesrovires', 'Sant Joan',
  'Sant Quirze', 'Sant Vicenç dels Horts', 'Santa Coloma de Cervelló', 'Terrassa Rambla', 'Universitat Autònoma',
  'Valldoreix', 'Vallparadís Universitat', 'Vallvidrera Inferior', 'Vallvidrera Superior', 'Volpelleres', 'el Palau',
];
// Tagged as train, but part of the metro
const METRO = ['Aeroport T1', 'Aeroport T2'];
// Tagged as train, but of no network: funiculars and park trains
const NO_NETWORK = ['Can Mercader', 'Parc de Montjuïc', 'Plaça del Funicular', 'Tibidabo', "Tren de l'Oreneta"];

// The original logos. crop: the symbol without its text, as x, y, width and height in the file; size: on the
// map, in px; white: the area behind the letter, painted white in case the file has it transparent.
const LOGOS = {
  metro: { file: 'metro.png', crop: [0, 0, 330, 248], size: [24, 18], white: [100, 66, 130, 116] },
  fgc: { file: 'fgc.png', crop: [0, 0, 206, 206], size: [16, 16], white: [2, 2, 202, 202] },
  rodalies: { file: 'rodalies.png', crop: [0, 0, 108, 114], size: [16, 17], white: [2, 2, 104, 110] },
};
const LOGO_RATIO = 3; // image pixels per px on the map, so that they are sharp on a phone

async function loadLogo({ file, crop, size, white }) {
  const img = new Image();
  img.src = `logos/${file}`;
  await img.decode();
  const [width, height] = size.map((v) => v * LOGO_RATIO);
  const canvas = Object.assign(document.createElement('canvas'), { width, height });
  const g = canvas.getContext('2d');
  const sx = width / crop[2], sy = height / crop[3];
  g.fillStyle = '#ffffff';
  g.fillRect(white[0] * sx, white[1] * sy, white[2] * sx, white[3] * sy);
  g.imageSmoothingQuality = 'high';
  g.drawImage(img, ...crop, 0, 0, width, height);
  return g.getImageData(0, 0, width, height);
}

// Metro, FGC and Rodalies stations, with the logo of their network, to help the visitor find their way. They are
// drawn under the bike stations. They are in the base map's own tiles, which repeat some of them: where two would
// overlap, MapLibre draws only one, the metro first. A name that does not fit is left out and its logo stays.
function addRailStations(map, logos) {
  for (const [network, image] of Object.entries(logos)) map.addImage(`logo-${network}`, image, { pixelRatio: LOGO_RATIO });
  const named = (names) => ['in', ['get', 'name'], ['literal', names]];
  const isSubway = ['==', ['get', 'subclass'], 'subway'];
  const byNetwork = (metro, fgc, rodalies) => ['case', named(FGC), fgc, ['any', isSubway, named(METRO)], metro, rodalies];
  map.addLayer({
    id: 'rail-stations', type: 'symbol', source: 'openmaptiles', 'source-layer': 'poi', minzoom: 14,
    filter: ['all', ['==', ['get', 'class'], 'railway'], ['match', ['get', 'subclass'], ['subway', 'station', 'halt'], true, false],
      ['!', named(NO_NETWORK)], ['any', isSubway, ['!=', ['get', 'name'], 'Paral·lel']]], // the train one is the funicular
    layout: {
      'icon-image': byNetwork('logo-metro', 'logo-fgc', 'logo-rodalies'),
      'symbol-sort-key': ['+', ['get', 'rank'], byNetwork(0, 1000, 1000)],
      'text-field': ['get', 'name'], 'text-font': [`${S.font} Regular`], 'text-size': 11, 'text-optional': true,
      'text-anchor': 'top', 'text-offset': [0, 0.9],
      'text-max-width': 8, 'text-padding': 8,
    },
    paint: { 'text-color': S.map.label, 'text-halo-color': S.map.land, 'text-halo-width': 1.5 },
  });
}

// --- Stations ---
// Out of service: it does not lend or take bikes, or its counts are missing or both zero
function isOff(s) {
  const bikes = s.num_vehicles_available;
  const docks = s.num_docks_available;
  return !s.is_renting || !s.is_returning || bikes === null || docks === null || bikes + docks === 0;
}

function toFeature(s) {
  const bikes = s.num_vehicles_available;
  const docks = s.num_docks_available;
  const off = isOff(s);
  const state = off ? 'off' : bikes === 0 ? 'empty' : docks === 0 ? 'full' : 'ok';
  // Rounded to 5%; a count of at least one always keeps a visible part
  let share = off ? -1 : Math.round((bikes / (bikes + docks)) * 20) * 5;
  if (state === 'ok') share = Math.min(95, Math.max(5, share));
  return {
    type: 'Feature',
    geometry: { type: 'Point', coordinates: [s.longitude, s.latitude] },
    properties: {
      key: `${s.system}:${s.station_id}`, system: s.system, state, ring: `ring-${s.system}-${share}`,
      letter: s.system === 'bicing' ? 'b' : 'a', bikes: String(bikes ?? ''), docks: String(docks ?? ''),
    },
  };
}

// The ring, in the hue of its system: bikes from the top, clockwise and solid; free docks fill the rest, soft
function ringImage({ solid, soft }, share) {
  const ratio = 2, size = 48, c = size / 2, r = 18;
  const canvas = Object.assign(document.createElement('canvas'), { width: size * ratio, height: size * ratio });
  const g = canvas.getContext('2d');
  g.scale(ratio, ratio);
  g.fillStyle = S.ui.surface;
  g.beginPath(); g.arc(c, c, r + 4, 0, 2 * Math.PI); g.fill();
  const arc = (from, to, color, width) => {
    g.strokeStyle = color; g.lineWidth = width;
    g.beginPath(); g.arc(c, c, r, from * 2 * Math.PI - Math.PI / 2, to * 2 * Math.PI - Math.PI / 2); g.stroke();
  };
  if (share < 0) arc(0, 1, S.off, 2);
  else if (share === 0) arc(0, 1, soft, 6);
  else if (share === 100) arc(0, 1, solid, 6);
  else {
    arc(0, share / 100, solid, 6);
    arc(share / 100, 1, soft, 6);
    // The parts are separated by straight strips: a gap between the arcs would widen outwards, like a wedge
    g.strokeStyle = S.ui.surface; g.lineWidth = 2.5;
    for (const at of [0, share / 100]) {
      const angle = at * 2 * Math.PI - Math.PI / 2;
      const x = Math.cos(angle), y = Math.sin(angle);
      g.beginPath(); g.moveTo(c + x * (r - 4), c + y * (r - 4)); g.lineTo(c + x * (r + 4), c + y * (r + 4)); g.stroke();
    }
  }
  return g.getImageData(0, 0, canvas.width, canvas.height);
}

// Puts the fill of each switch under its chosen option, and gives the legends the height of the one in view.
// The movement is in the CSS.
function arrange() {
  for (const id of ['modes', 'units']) {
    const chosen = $(id).querySelector('[aria-pressed="true"]');
    if (!chosen.offsetWidth) continue; // its panel is not on screen
    $(id).style.setProperty('--x', `${chosen.offsetLeft}px`);
    $(id).style.setProperty('--w', `${chosen.offsetWidth}px`);
  }
  $('legends').style.height = `${$('legends').querySelector('.open').offsetHeight}px`;
}
addEventListener('resize', arrange);
document.fonts.ready.then(arrange); // the typeface changes the width of the options

// The two modes of the map: normal (systems) and status (empty, full and out-of-service stations)
let mode = 'normal';
let onMode = () => {}; // repaints the dots, once the map has them
function setMode(next) {
  mode = next;
  for (const b of $('modes').children) b.setAttribute('aria-pressed', b.dataset.mode === mode);
  $('legend-normal').classList.toggle('open', mode === 'normal');
  $('legend-status').classList.toggle('open', mode === 'status');
  arrange();
  onMode();
}
$('modes').addEventListener('click', (e) => { if (e.target.dataset.mode) setMode(e.target.dataset.mode); });
setMode(mode);

function addStations(map, features) {
  for (const share of [-1, ...Array.from({ length: 21 }, (_, i) => i * 5)]) {
    for (const [system, colors] of Object.entries(S.systems)) {
      map.addImage(`ring-${system}-${share}`, ringImage(colors, share), { pixelRatio: 2 });
    }
  }
  map.addSource('stations', { type: 'geojson', data: { type: 'FeatureCollection', features } });

  const byZoom = (...stops) => ['interpolate', ['linear'], ['zoom'], ...stops];
  const byState = (empty, full, off, ok) => ['match', ['get', 'state'], 'empty', empty, 'full', full, 'off', off, ok];
  const bySystem = (shade) => ['match', ['get', 'system'], 'bicing', BICING[shade], AMBICI[shade]];
  const system = bySystem('solid');
  const systemOrOff = ['case', ['==', ['get', 'state'], 'off'], S.off, system];
  const order = byState(3, 2, 1, 0); // empty, full and out-of-service stations are drawn over the rest

  // The dots of the far view. Every dot has the same outer size in both modes: an empty station's outline
  // is taken from its radius. The dots turn into rings between zoom RING and RING_END; from there on, the
  // dot is the centre of the ring and both modes are equal.
  const RING = 13.5, RING_END = 14;
  const DOTS = {
    normal: {
      'circle-radius': byZoom(10, 1.8, 12, 3.4, RING, 4.8, RING_END, 7, 16, 11),
      'circle-color': byZoom(RING, system, RING_END, systemOrOff),
      'circle-stroke-color': S.ui.surface,
      'circle-stroke-width': byZoom(10, 0.3, RING, 0.6, RING_END, 0),
    },
    status: {
      'circle-radius': byZoom(10, byState(1.1, 1.8, 1.8, 1.8), 12, byState(2.6, 3.4, 3.4, 3.4), RING, byState(3.6, 4.8, 4.8, 4.8), RING_END, 7, 16, 11),
      'circle-color': byZoom(RING, byState('#ffffff', system, S.off, bySystem('soft')), RING_END, systemOrOff),
      'circle-stroke-color': byState(system, S.ui.surface, S.ui.surface, S.ui.surface),
      'circle-stroke-width': byZoom(10, byState(1, 0.3, 0.3, 0.3), 12, byState(1.4, 0.5, 0.5, 0.5), RING, byState(1.8, 0.6, 0.6, 0.6), RING_END, 0),
    },
  };

  map.addLayer({
    id: 'selected', type: 'circle', source: 'stations', filter: ['==', ['get', 'key'], ''],
    paint: { 'circle-radius': byZoom(11, 7, RING, 10, RING_END, 21, 16, 30), 'circle-color': S.ui.text, 'circle-opacity': 0.9 },
  });
  map.addLayer({
    id: 'rings', type: 'symbol', source: 'stations', minzoom: RING,
    layout: { 'icon-image': ['get', 'ring'], 'icon-size': byZoom(RING, 0.5, RING_END, 0.8, 16, 1.15),'icon-allow-overlap': true, 'icon-ignore-placement': true, 'symbol-sort-key': order },
    paint: { 'icon-opacity': byZoom(RING, 0, RING_END, 1) },
  });
  // One layer of dots per mode, with the status one on top: changing the mode fades it in or out. The normal
  // one is hidden only once it is covered, so the map never shows through the dots.
  for (const [id, dotsMode] of [['dots', 'normal'], ['dots-status', 'status']]) {
    const opacity = dotsMode === mode ? 1 : 0;
    map.addLayer({
      id, type: 'circle', source: 'stations',
      layout: { 'circle-sort-key': order },
      paint: { ...DOTS[dotsMode], 'circle-opacity': opacity, 'circle-stroke-opacity': opacity },
    });
  }
  const FADE = matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 300; // ms
  const fade = (layer, opacity, transition) => {
    for (const property of ['circle-opacity', 'circle-stroke-opacity']) {
      map.setPaintProperty(layer, `${property}-transition`, transition);
      map.setPaintProperty(layer, property, opacity);
    }
  };
  onMode = () => {
    const status = mode === 'status';
    fade('dots-status', status ? 1 : 0, { duration: FADE, delay: 0 });
    fade('dots', status ? 0 : 1, { duration: 0, delay: status ? FADE : 0 });
  };
  map.addLayer({
    id: 'letters', type: 'symbol', source: 'stations', minzoom: 13.8,
    layout: { 'text-field': ['get', 'letter'], 'text-font': [`${S.font} Bold`], 'text-size': byZoom(13.8, 9, 16, 14), 'text-allow-overlap': true, 'text-ignore-placement': true,
      // The "a" has no ascender, so it looks low where the "b" looks centred: it is raised, in parts of its size
      'text-offset': ['match', ['get', 'letter'], 'a', ['literal', [0, -0.09]], ['literal', [0, 0]]] },
    paint: { 'text-color': '#ffffff', 'text-opacity': byZoom(13.8, 0, 14.1, 1) },
  });
  map.addLayer({
    id: 'numbers', type: 'symbol', source: 'stations', minzoom: 14.5, filter: ['!=', ['get', 'state'], 'off'],
    layout: {
      'text-field': ['format', ['get', 'bikes'], { 'text-color': bySystem('bikesText') }, '  ', {}, ['get', 'docks'], { 'text-color': bySystem('docksText') }],
      'text-font': [`${S.font} Bold`], 'text-size': byZoom(14.5, 13, 16, 16), 'text-anchor': 'top', 'text-offset': [0, 1.6],
      'text-allow-overlap': true, 'text-ignore-placement': true,
    },
    paint: { 'text-halo-color': S.ui.surface, 'text-halo-width': 2, 'text-opacity': byZoom(14.5, 0, 14.8, 1) },
  });
}

// --- Station card ---
function openCard(map, s) {
  const off = isOff(s); // no figures: they are missing or of no use to the visitor
  $('card').style.setProperty('--bikes', S.systems[s.system].solid);
  $('card').style.setProperty('--docks', S.systems[s.system].soft);
  $('card-system').textContent = s.system;
  $('card-name').textContent = s.name;
  $('card-off').hidden = !off;
  for (const el of [$('card-bikes').parentElement, $('card-docks').parentElement, $('card-bar')]) el.hidden = off;
  $('card-capacity').parentElement.hidden = !s.capacity; // some out-of-service stations come with a capacity of 0
  $('card-bikes').textContent = s.num_vehicles_available;
  $('card-docks').textContent = s.num_docks_available;
  $('card-bar').children[0].style.flex = s.num_vehicles_available || 0;
  $('card-bar').children[1].style.flex = s.num_docks_available || 0;
  $('card-capacity').textContent = s.capacity;
  // Places that are neither a bike nor a free dock. The source does not say why, so the note gives no cause.
  // Below 0 there are more bikes and docks than places, which +P explains where there is one.
  const missing = off || !s.capacity ? 0 : s.capacity - s.num_vehicles_available - s.num_docks_available;
  const notes = [ // one line each; fixed texts, with only a number and the system's name from the data
    s.has_plus_p && 'Estación <strong>+P</strong>',
    s.is_frozen && !off && 'El recuento lleva tiempo sin cambiar y puede no ser correcto',
    missing > 0 && `${missing} ${missing === 1 ? 'plaza no disponible' : 'plazas no disponibles'}, según ${s.system}`,
    missing < 0 && !s.has_plus_p && `Más bicis y huecos que plazas, según ${s.system}`,
  ];
  $('card-notes').innerHTML = notes.filter(Boolean).map((note) => `<p>${note}</p>`).join('');
  $('card-time').textContent = `Datos de las ${localTime(s.captured_at)}`;
  $('card').hidden = false;
  document.body.classList.add('has-card');
  map.setFilter('selected', ['==', ['get', 'key'], `${s.system}:${s.station_id}`]);
}
function closeCard(map) {
  $('card').hidden = true;
  document.body.classList.remove('has-card');
  map.setFilter('selected', ['==', ['get', 'key'], '']);
}

// --- Chart of the fleet's use, with invented data every 15 minutes ---
const bump = (h, at, width) => Math.exp(-(((h - at) / width) ** 2) / 2);
const hours = Array.from({ length: 97 }, (_, i) => i / 4);
const FLEET = { bicing: 7000, ambici: 2500 };
const usage = {
  bicing: hours.map((h) => 1 + 11 * bump(h, 8.6, 1) + 7 * bump(h, 14.4, 1.7) + 12 * bump(h, 18.6, 1.8)),
  ambici: hours.map((h) => 0.6 + 7 * bump(h, 8.1, 1) + 4 * bump(h, 14.2, 1.6) + 7 * bump(h, 18.1, 1.7)),
};
usage.total = hours.map((_, i) => (usage.bicing[i] * FLEET.bicing + usage.ambici[i] * FLEET.ambici) / (FLEET.bicing + FLEET.ambici));
const LINES = [
  { id: 'total', name: 'Total', color: S.ui.text, fleet: FLEET.bicing + FLEET.ambici },
  { id: 'bicing', name: 'bicing', color: BICING.solid, fleet: FLEET.bicing },
  { id: 'ambici', name: 'ambici', color: AMBICI.solid, fleet: FLEET.ambici },
];
// The chart shows one unit at a time; the table above it always shows both
const UNITS = {
  share: { marks: [0, 5, 10, 15], label: (v) => `${v}%`, value: (l, i) => usage[l.id][i] },
  bikes: { marks: [0, 400, 800, 1200], label: (v) => String(v), value: (l, i) => (usage[l.id][i] / 100) * l.fleet },
};
let unit = 'bikes';
const PLOT = { left: 38, right: 6, top: 6, bottom: 20 };
let at = 34; // 08:30

function drawChart() {
  const box = $('plot').getBoundingClientRect();
  if (!box.width) return;
  const { left, right, top, bottom } = PLOT;
  const { marks, label, value } = UNITS[unit];
  const max = marks.at(-1);
  const x = (i) => left + (i / 96) * (box.width - left - right);
  const y = (v) => box.height - bottom - (v / max) * (box.height - top - bottom);
  const grid = marks.map((v) => `<line x1="${left}" x2="${box.width - right}" y1="${y(v)}" y2="${y(v)}" stroke="${S.ui.line}"/><text x="${left - 6}" y="${y(v) + 4}" text-anchor="end">${label(v)}</text>`).join('');
  const ticks = [0, 6, 12, 18, 24].map((h) => `<text x="${x(h * 4)}" y="${box.height - 4}" text-anchor="${h === 24 ? 'end' : 'middle'}">${h}h</text>`).join('');
  const lines = [...LINES].reverse().map((l) => `<polyline fill="none" stroke="${l.color}" stroke-width="2" stroke-linejoin="round" points="${hours.map((_, i) => `${x(i)},${y(value(l, i))}`).join(' ')}"/>`).join('');
  const cursor = `<line x1="${x(at)}" x2="${x(at)}" y1="${top}" y2="${box.height - bottom}" stroke="${S.ui.text}"/>`
    + LINES.map((l) => `<circle cx="${x(at)}" cy="${y(value(l, at))}" r="4.5" fill="${l.color}" stroke="${S.ui.surface}" stroke-width="2"/>`).join('');
  $('plot').innerHTML = `<svg viewBox="0 0 ${box.width} ${box.height}">${grid}${ticks}${lines}${cursor}</svg>`;

  const minutes = at * 15;
  $('usage-time').textContent = `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}h`;
  $('usage-values').innerHTML = LINES.map((l) => {
    const share = usage[l.id][at];
    return `<tr><td><i class="line-key" style="background:${l.color}"></i>${l.name}</td><td>${Math.round((share / 100) * l.fleet).toLocaleString('es-ES')}</td><td>${share.toFixed(1).replace('.', ',')} %</td></tr>`;
  }).join('');
}
function moveCursor(event) {
  const box = $('plot').getBoundingClientRect();
  at = Math.min(96, Math.max(0, Math.round(((event.clientX - box.left - PLOT.left) / (box.width - PLOT.left - PLOT.right)) * 96)));
  drawChart();
}
$('units').addEventListener('click', (e) => {
  if (!e.target.dataset.unit) return;
  unit = e.target.dataset.unit;
  for (const b of $('units').children) b.setAttribute('aria-pressed', b === e.target);
  arrange();
  drawChart();
});
$('plot').addEventListener('pointerdown', (e) => { $('plot').setPointerCapture(e.pointerId); moveCursor(e); });
$('plot').addEventListener('pointermove', moveCursor);
$('plot').addEventListener('keydown', (e) => {
  const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
  if (!step) return;
  e.preventDefault();
  at = Math.min(96, Math.max(0, at + step));
  drawChart();
});
// The title box and the menu do not fit side by side on a phone, so opening one folds the other
function unfold(id, open) {
  $(id).classList.toggle('open', open);
  $(`${id}-toggle`).setAttribute('aria-expanded', open);
}
let titleTimer; // folds the title box by itself, unless the visitor has used it before
for (const [id, other] of [['title', 'menu'], ['menu', 'title']]) {
  $(`${id}-toggle`).addEventListener('click', () => {
    clearTimeout(titleTimer);
    unfold(id, !$(id).classList.contains('open'));
    unfold(other, false);
  });
}
document.addEventListener('pointerdown', (e) => { if (!$('menu').contains(e.target)) unfold('menu', false); });
$('usage-toggle').addEventListener('click', () => {
  $('usage-toggle').setAttribute('aria-expanded', $('usage').classList.toggle('open'));
  drawChart();
});
const showCredits = (open) => {
  $('credits').classList.toggle('open', open);
  $('credits-toggle').setAttribute('aria-expanded', open);
};
$('credits-toggle').addEventListener('click', () => showCredits(!$('credits').classList.contains('open')));
addEventListener('resize', drawChart);

// --- Start ---
async function start() {
  const [logos, style, data] = await Promise.all([
    Promise.all(Object.entries(LOGOS).map(async ([network, logo]) => [network, await loadLogo(logo)])).then(Object.fromEntries),
    fetch('https://tiles.openfreemap.org/styles/positron').then((r) => r.json()),
    fetch('../data/latest-station-count.json').then((r) => {
      if (!r.ok) throw new Error('Falta data/latest-station-count.json (ver README)');
      return r.json();
    }),
  ]);
  $('data-time').textContent = `Datos del ${localDayAndTime(data.data_instant)}`;
  // The mock-up does not work out whether the data is late: ?late in the address shows how the notice looks
  $('late').textContent = `Datos atrasados: ${localDayAndTime(data.data_instant)}`;
  $('late').hidden = !new URLSearchParams(location.search).has('late');

  const camera = { center: isPhone ? [2.150, 41.395] : [2.130, 41.395], zoom: isPhone ? 11 : 12 };
  // The visitor cannot leave this area, from Tarragona to Lloret de Mar. It is as tall as the tallest phones show at
  // the farthest zoom: a lower one would force them closer, and the metropolitan area would no longer fit.
  const area = [[1.2, 40.9], [3.0, 41.9]]; // south-west and north-east corners, as longitude and latitude
  const map = new maplibregl.Map({ container: 'map', style: repaint(style), ...camera, minZoom: 9, maxBounds: area, attributionControl: false, dragRotate: false });
  map.touchZoomRotate.disableRotation();
  // The credits fold after 5 s on screen, or as soon as the visitor moves the map
  map.once('load', () => setTimeout(() => showCredits(false), 5000));
  map.once('movestart', () => showCredits(false));
  // The title box does the same after 3 s; on a computer the CSS keeps it unfolded
  map.once('load', () => { titleTimer = setTimeout(() => unfold('title', false), 3000); });
  map.once('movestart', () => unfold('title', false));

  const stations = data.stations.filter((s) => s.latitude !== null && s.longitude !== null);
  const byKey = new Map(stations.map((s) => [`${s.system}:${s.station_id}`, s]));
  map.on('load', () => {
    addRailStations(map, logos);
    addStations(map, stations.map(toFeature));
    map.on('click', (e) => {
      // A finger is less exact than a mouse: any station within 14 px counts, the nearest first
      const { x, y } = e.point;
      const distance = (f) => { const p = map.project(f.geometry.coordinates); return Math.hypot(p.x - x, p.y - y); };
      const hit = map.queryRenderedFeatures([[x - 14, y - 14], [x + 14, y + 14]], { layers: ['dots', 'dots-status'] }).sort((a, b) => distance(a) - distance(b))[0];
      if (hit) openCard(map, byKey.get(hit.properties.key)); else closeCard(map);
    });
    $('card-close').addEventListener('click', () => closeCard(map));
  });
  drawChart();
}
start().catch((error) => { $('data-time').textContent = error.message; });
