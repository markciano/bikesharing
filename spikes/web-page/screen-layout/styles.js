// The visual style of the mock-up: colours, typeface and corners.
// Input: none. Output: window.STYLE, read by mockup.js.
window.STYLE = {
  font: 'Inter',
  map: { land: '#f1f1f0', park: '#e8e8e6', water: '#d9dadb', building: '#e9e9e7', road: '#ffffff', minor: '#fafafa', casing: '#dededc', rail: '#dcdcda', label: '#6f6f6d', street: '#868684', streetSize: 0.92 }, // street: names of the streets; streetSize: against the base map's own
  ui: { surface: '#ffffff', text: '#1c1c1b', muted: '#666664', line: '#e2e2e0', radius: '14px' },
  // Each system has one hue. solid: dots and bikes; soft: free docks and stations without problems in the
  // status mode; bikesText and docksText: the numbers, darker so that they can be read on white (4.5:1).
  // Bicing's docksText stays at about 3.2:1: any darker and it no longer looks like the soft red of the ring.
  // The red is AMBici's Bright Red U; the blue approximates its Reflex Blue U.
  systems: {
    bicing: { solid: '#ff3b0f', soft: '#ffb3a1', bikesText: '#d92b00', docksText: '#e8694f' },
    ambici: { solid: '#344893', soft: '#aeb6d6', bikesText: '#344893', docksText: '#6673a9' },
  },
  off: '#7d7d7b',
};
