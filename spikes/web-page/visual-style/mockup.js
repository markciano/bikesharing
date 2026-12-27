// Draws one mock-up: greyscale base map, the stations at three distances (s024 D3), the station card (D4)
// and the chart of the fleet's use (D2).
// Inputs: styles.js, ../data/latest-station-count.json, and ?style= and ?view= in the address.
// Output: the page. The chart's data is invented: the daily file is not published yet.
const params = new URLSearchParams(location.search);
const S = window.STYLES[params.get('style')] || window.STYLES.a;
const view = params.get('view') || 'far';
const isPhone = innerWidth < 800;
const $ = (id) => document.getElementById(id);
const SYSTEM_NAME = { bicing: 'Bicing', ambici: 'AMBici' };

// --- Style variables for the CSS ---
const vars = { font: `"${S.font}"`, land: S.map.land, ...S.ui, bikes: S.bikes, docks: S.docks, bicing: S.bicing, ambici: S.ambici, off: S.off };
for (const [key, value] of Object.entries(vars)) document.documentElement.style.setProperty(`--${key}`, value);
document.body.classList.toggle('dark', S.dark);
document.title = S.name;

const localTime = (iso) => new Intl.DateTimeFormat('es-ES', { timeZone: 'Europe/Madrid', hour: '2-digit', minute: '2-digit' }).format(new Date(iso));
const localDay = (date) => new Intl.DateTimeFormat('es-ES', { timeZone: 'Europe/Madrid', day: 'numeric', month: 'long' }).format(date);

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
      key: `${s.system}:${s.station_id}`, system: s.system, state, ring: `ring-${share}`,
      letter: s.system === 'bicing' ? 'B' : 'A', bikes: String(bikes ?? ''), docks: String(docks ?? ''),
    },
  };
}

// The ring: bikes from the top, clockwise and thicker; free docks fill the rest, thinner
function ringImage(share) {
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
  else if (share === 0) arc(0, 1, S.docks, 3);
  else if (share === 100) arc(0, 1, S.bikes, 6);
  else {
    const gap = 0.012;
    arc(gap, share / 100 - gap, S.bikes, 6);
    arc(share / 100 + gap, 1 - gap, S.docks, 3);
  }
  return g.getImageData(0, 0, canvas.width, canvas.height);
}

function addStations(map, features) {
  for (const share of [-1, ...Array.from({ length: 21 }, (_, i) => i * 5)]) {
    map.addImage(`ring-${share}`, ringImage(share), { pixelRatio: 2 });
  }
  map.addSource('stations', { type: 'geojson', data: { type: 'FeatureCollection', features } });

  const byZoom = (...stops) => ['interpolate', ['linear'], ['zoom'], ...stops];
  const byState = (empty, full, off, ok) => ['match', ['get', 'state'], 'empty', empty, 'full', full, 'off', off, ok];
  const system = ['match', ['get', 'system'], 'bicing', S.bicing, S.ambici];
  const systemOrOff = ['case', ['==', ['get', 'state'], 'off'], S.off, system];
  const order = byState(2, 3, 0, 1); // empty and full stations are drawn over the rest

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
    paint: {
      'circle-radius': byZoom(10, byState(2.2, 3, 1.6, 1.8), 12, byState(4, 5.6, 2.8, 3.4), 13.2, 5.5, 14, 8, 16, 11),
      'circle-color': byZoom(12.7, byState(S.ui.surface, S.bikes, S.off, system), 13.2, systemOrOff),
      'circle-stroke-color': byState(S.docks, S.ui.surface, S.ui.surface, S.ui.surface),
      'circle-stroke-width': byZoom(10, byState(1.4, 0.6, 0.3, 0.3), 12.7, byState(2.2, 1, 0.6, 0.6), 13.2, 0),
    },
  });
  map.addLayer({
    id: 'letters', type: 'symbol', source: 'stations', minzoom: 13.1,
    layout: { 'text-field': ['get', 'letter'], 'text-font': ['Noto Sans Bold'], 'text-size': byZoom(13, 8, 14, 10, 16, 14), 'text-allow-overlap': true, 'text-ignore-placement': true },
    paint: { 'text-color': S.dark ? '#141516' : '#ffffff', 'text-opacity': byZoom(13.1, 0, 13.4, 1) },
  });
  map.addLayer({
    id: 'numbers', type: 'symbol', source: 'stations', minzoom: 14.5, filter: ['!=', ['get', 'state'], 'off'],
    layout: {
      'text-field': ['format', ['get', 'bikes'], { 'text-color': S.bikes }, '  ', {}, ['get', 'docks'], { 'text-color': S.docks }],
      'text-font': ['Noto Sans Bold'], 'text-size': byZoom(14.5, 13, 16, 16), 'text-anchor': 'top', 'text-offset': [0, 1.6],
      'text-allow-overlap': true, 'text-ignore-placement': true,
    },
    paint: { 'text-halo-color': S.ui.surface, 'text-halo-width': 2, 'text-opacity': byZoom(14.5, 0, 14.8, 1) },
  });
}

// --- Station card ---
function openCard(map, s) {
  const known = s.num_vehicles_available !== null && s.num_docks_available !== null;
  $('card-system').textContent = SYSTEM_NAME[s.system];
  $('card-name').textContent = s.name;
  $('card-bikes').textContent = s.num_vehicles_available ?? '–';
  $('card-docks').textContent = s.num_docks_available ?? '–';
  $('card-bar').hidden = !known;
  $('card-bar').children[0].style.flex = s.num_vehicles_available || 0;
  $('card-bar').children[1].style.flex = s.num_docks_available || 0;
  $('card-capacity').textContent = `Capacidad: ${s.capacity} anclajes`;
  $('card-notes').textContent = [
    (!s.is_renting || !s.is_returning) && 'Estación fuera de servicio.',
    s.is_frozen && 'El recuento lleva tiempo sin cambiar y puede no ser correcto.',
    s.has_plus_p && 'Estación +P: si está llena, puedes dejar la bici junto a los anclajes.',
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
  { id: 'total', name: 'Total', color: S.ui.text, fleet: FLEET.bicing + FLEET.ambici },
  { id: 'bicing', name: 'Bicing', color: S.bicing, fleet: FLEET.bicing },
  { id: 'ambici', name: 'AMBici', color: S.ambici, fleet: FLEET.ambici },
];
let at = 34; // 08:30

function drawChart() {
  const box = $('plot').getBoundingClientRect();
  if (!box.width) return;
  const left = 32, right = 6, top = 6, bottom = 20, max = 15;
  const x = (i) => left + (i / 96) * (box.width - left - right);
  const y = (v) => box.height - bottom - (v / max) * (box.height - top - bottom);
  const grid = [0, 5, 10, 15].map((v) => `<line x1="${left}" x2="${box.width - right}" y1="${y(v)}" y2="${y(v)}" stroke="${S.ui.line}" stroke-opacity="${S.ui.radius === '0px' ? 0.2 : 1}"/><text x="${left - 6}" y="${y(v) + 4}" text-anchor="end">${v}%</text>`).join('');
  const ticks = [0, 6, 12, 18, 24].map((h) => `<text x="${x(h * 4)}" y="${box.height - 4}" text-anchor="${h === 24 ? 'end' : 'middle'}">${h} h</text>`).join('');
  const lines = [...LINES].reverse().map((l) => `<polyline fill="none" stroke="${l.color}" stroke-width="2" stroke-linejoin="round" points="${usage[l.id].map((v, i) => `${x(i)},${y(v)}`).join(' ')}"/>`).join('');
  const cursor = `<line x1="${x(at)}" x2="${x(at)}" y1="${top}" y2="${box.height - bottom}" stroke="${S.ui.text}"/>`
    + LINES.map((l) => `<circle cx="${x(at)}" cy="${y(usage[l.id][at])}" r="4.5" fill="${l.color}" stroke="${S.ui.surface}" stroke-width="2"/>`).join('');
  $('plot').innerHTML = `<svg viewBox="0 0 ${box.width} ${box.height}">${grid}${ticks}${lines}${cursor}</svg>`;

  const minutes = at * 15;
  $('usage-time').textContent = `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;
  $('usage-values').innerHTML = LINES.map((l) => {
    const share = usage[l.id][at];
    return `<tr><td><i class="line-key" style="background:${l.color}"></i>${l.name}</td><td>${share.toFixed(1).replace('.', ',')} %</td><td>${Math.round((share / 100) * l.fleet).toLocaleString('es-ES')}</td></tr>`;
  }).join('');
}
function moveCursor(event) {
  const box = $('plot').getBoundingClientRect();
  at = Math.min(96, Math.max(0, Math.round(((event.clientX - box.left - 32) / (box.width - 38)) * 96)));
  drawChart();
}
$('plot').addEventListener('pointerdown', (e) => { $('plot').setPointerCapture(e.pointerId); moveCursor(e); });
$('plot').addEventListener('pointermove', moveCursor);
$('plot').addEventListener('keydown', (e) => {
  const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
  if (!step) return;
  e.preventDefault();
  at = Math.min(96, Math.max(0, at + step));
  drawChart();
});
$('usage-toggle').addEventListener('click', () => {
  $('usage-toggle').setAttribute('aria-expanded', $('usage').classList.toggle('open'));
  drawChart();
});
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
  $('data-time').textContent = `Datos de las ${localTime(data.data_instant)} · ${localDay(new Date(data.data_instant))}`;
  $('usage-day').textContent = localDay(new Date(new Date(data.data_instant) - 24 * 3600 * 1000));

  const centre = [2.1700, 41.3900];
  const camera = {
    far: { center: isPhone ? [2.150, 41.395] : [2.130, 41.395], zoom: isPhone ? 11 : 12 },
    medium: { center: centre, zoom: 13.6 },
    near: { center: centre, zoom: 15.2 },
    card: { center: centre, zoom: 15.2 },
  }[view] || { center: centre, zoom: 12 };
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
    if (view === 'card') {
      const away = (s) => Math.hypot(s.longitude - centre[0], s.latitude - centre[1]);
      openCard(map, [...stations].sort((a, b) => away(a) - away(b))[0]);
    }
  });
  drawChart();
}
start().catch((error) => { $('data-time').textContent = error.message; });
