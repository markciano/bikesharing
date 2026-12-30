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
  return style;
}

// --- Stations ---
function toFeature(s) {
  const bikes = s.num_vehicles_available;
  const docks = s.num_docks_available;
  const off = !s.is_renting || !s.is_returning || bikes === null || docks === null || bikes + docks === 0;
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
    const gap = 0.012;
    arc(gap, share / 100 - gap, solid, 6);
    arc(share / 100 + gap, 1 - gap, soft, 6);
  }
  return g.getImageData(0, 0, canvas.width, canvas.height);
}

// The two modes of the map: normal (systems) and status (empty, full and out-of-service stations)
let mode = 'normal';
let onMode = () => {}; // repaints the dots, once the map has them
function setMode(next) {
  mode = next;
  for (const b of $('modes').children) b.setAttribute('aria-pressed', b.dataset.mode === mode);
  $('legend-normal').hidden = mode !== 'normal';
  $('legend-status').hidden = mode !== 'status';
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
  // is taken from its radius. From zoom 13.2 on, the dot is the centre of the ring and both modes are equal.
  const DOTS = {
    normal: {
      'circle-radius': byZoom(10, 1.8, 12, 3.4, 13.2, 5.5, 14, 8, 16, 11),
      'circle-color': byZoom(12.7, system, 13.2, systemOrOff),
      'circle-stroke-color': S.ui.surface,
      'circle-stroke-width': byZoom(10, 0.3, 12.7, 0.6, 13.2, 0),
    },
    status: {
      'circle-radius': byZoom(10, byState(1.1, 1.8, 1.8, 1.8), 12, byState(2.6, 3.4, 3.4, 3.4), 13.2, 5.5, 14, 8, 16, 11),
      'circle-color': byZoom(12.7, byState('#ffffff', system, S.off, bySystem('soft')), 13.2, systemOrOff),
      'circle-stroke-color': byState(system, S.ui.surface, S.ui.surface, S.ui.surface),
      'circle-stroke-width': byZoom(10, byState(1, 0.3, 0.3, 0.3), 12.7, byState(1.4, 0.6, 0.6, 0.6), 13.2, 0),
    },
  };

  map.addLayer({
    id: 'selected', type: 'circle', source: 'stations', filter: ['==', ['get', 'key'], ''],
    paint: { 'circle-radius': byZoom(11, 9, 13, 16, 16, 30), 'circle-color': S.ui.text, 'circle-opacity': 0.9 },
  });
  map.addLayer({
    id: 'rings', type: 'symbol', source: 'stations', minzoom: 12.7,
    layout: { 'icon-image': ['get', 'ring'], 'icon-size': byZoom(12.7, 0.5, 14, 0.85, 16, 1.15), 'icon-allow-overlap': true, 'icon-ignore-placement': true, 'symbol-sort-key': order },
    paint: { 'icon-opacity': byZoom(12.7, 0, 13.2, 1) },
  });
  map.addLayer({
    id: 'dots', type: 'circle', source: 'stations',
    layout: { 'circle-sort-key': order },
    paint: DOTS[mode],
  });
  onMode = () => {
    for (const [property, value] of Object.entries(DOTS[mode])) map.setPaintProperty('dots', property, value);
  };
  map.addLayer({
    id: 'letters', type: 'symbol', source: 'stations', minzoom: 13.1,
    layout: { 'text-field': ['get', 'letter'], 'text-font': ['Noto Sans Bold'], 'text-size': byZoom(13, 8, 14, 10, 16, 14), 'text-allow-overlap': true, 'text-ignore-placement': true },
    paint: { 'text-color': '#ffffff', 'text-opacity': byZoom(13.1, 0, 13.4, 1) },
  });
  map.addLayer({
    id: 'numbers', type: 'symbol', source: 'stations', minzoom: 14.5, filter: ['!=', ['get', 'state'], 'off'],
    layout: {
      'text-field': ['format', ['get', 'bikes'], { 'text-color': bySystem('bikesText') }, '  ', {}, ['get', 'docks'], { 'text-color': bySystem('docksText') }],
      'text-font': ['Noto Sans Bold'], 'text-size': byZoom(14.5, 13, 16, 16), 'text-anchor': 'top', 'text-offset': [0, 1.6],
      'text-allow-overlap': true, 'text-ignore-placement': true,
    },
    paint: { 'text-halo-color': S.ui.surface, 'text-halo-width': 2, 'text-opacity': byZoom(14.5, 0, 14.8, 1) },
  });
}

// --- Station card ---
function openCard(map, s) {
  const known = s.num_vehicles_available !== null && s.num_docks_available !== null;
  $('card').style.setProperty('--bikes', S.systems[s.system].solid);
  $('card').style.setProperty('--docks', S.systems[s.system].soft);
  $('card-system').textContent = s.system;
  $('card-name').textContent = s.name;
  $('card-bikes').textContent = s.num_vehicles_available ?? '–';
  $('card-docks').textContent = s.num_docks_available ?? '–';
  $('card-bar').hidden = !known;
  $('card-bar').children[0].style.flex = s.num_vehicles_available || 0;
  $('card-bar').children[1].style.flex = s.num_docks_available || 0;
  $('card-capacity').textContent = `Capacidad: ${s.capacity}`;
  $('card-notes').innerHTML = [ // fixed texts only, never data
    (!s.is_renting || !s.is_returning) && 'Estación fuera de servicio.',
    s.is_frozen && 'El recuento lleva tiempo sin cambiar y puede no ser correcto.',
    s.has_plus_p && 'Estación <strong>+P</strong>',
  ].filter(Boolean).join(' ');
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
  { id: 'total', name: 'total', color: S.ui.text, fleet: FLEET.bicing + FLEET.ambici },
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
function toggleUsage() {
  $('usage-toggle').setAttribute('aria-expanded', $('usage').classList.toggle('open'));
  drawChart();
}
$('usage-toggle').addEventListener('click', toggleUsage);
if (!isPhone) toggleUsage(); // it starts open on a computer and closed on a phone
addEventListener('resize', drawChart);

// --- Start ---
async function start() {
  const [style, data] = await Promise.all([
    fetch('https://tiles.openfreemap.org/styles/positron').then((r) => r.json()),
    fetch('../data/latest-station-count.json').then((r) => {
      if (!r.ok) throw new Error('Falta data/latest-station-count.json (ver README)');
      return r.json();
    }),
  ]);
  $('data-time').textContent = `Datos del ${localDayAndTime(data.data_instant)}`;

  const camera = { center: isPhone ? [2.150, 41.395] : [2.130, 41.395], zoom: isPhone ? 11 : 12 };
  const map = new maplibregl.Map({ container: 'map', style: repaint(style), ...camera, minZoom: 9, attributionControl: { compact: true }, dragRotate: false });
  map.touchZoomRotate.disableRotation();

  const stations = data.stations.filter((s) => s.latitude !== null && s.longitude !== null);
  const byKey = new Map(stations.map((s) => [`${s.system}:${s.station_id}`, s]));
  map.on('load', () => {
    addStations(map, stations.map(toFeature));
    map.on('click', (e) => {
      // A finger is less exact than a mouse: any station within 14 px counts, the nearest first
      const { x, y } = e.point;
      const distance = (f) => { const p = map.project(f.geometry.coordinates); return Math.hypot(p.x - x, p.y - y); };
      const hit = map.queryRenderedFeatures([[x - 14, y - 14], [x + 14, y + 14]], { layers: ['dots'] }).sort((a, b) => distance(a) - distance(b))[0];
      if (hit) openCard(map, byKey.get(hit.properties.key)); else closeCard(map);
    });
    $('card-close').addEventListener('click', () => closeCard(map));
  });
  drawChart();
}
start().catch((error) => { $('data-time').textContent = error.message; });
