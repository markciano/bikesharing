// The three visual styles under comparison: everything that differs between the mock-ups is here.
// Input: none. Output: window.STYLES, read by mockup.js and index.html.
window.STYLES = {
  a: {
    name: 'A. Papel',
    font: 'Inter',
    dark: false,
    map: { land: '#f1f1f0', park: '#e8e8e6', water: '#d9dadb', building: '#e9e9e7', road: '#ffffff', minor: '#fafafa', casing: '#dededc', rail: '#dcdcda', label: '#6f6f6d' },
    ui: { surface: '#ffffff', text: '#1c1c1b', muted: '#666664', line: '#e2e2e0', radius: '14px' },
    bikes: '#e8590c', docks: '#0b4f9e', bicing: '#8e6bb0', ambici: '#5f8558', off: '#a3a3a1',
  },
  b: {
    name: 'B. Noche',
    font: 'Geist',
    dark: true,
    map: { land: '#1b1c1e', park: '#202123', water: '#111213', building: '#222325', road: '#34363a', minor: '#292b2e', casing: '#1b1c1e', rail: '#2b2d30', label: '#9a9c9f' },
    ui: { surface: '#141516', text: '#f3f3f2', muted: '#a5a6a8', line: '#323437', radius: '14px' },
    bikes: '#f59a0b', docks: '#1787d9', bicing: '#b79ad6', ambici: '#5e9468', off: '#6d6f72',
  },
  c: {
    name: 'C. Plano',
    font: 'Space Grotesk',
    dark: false,
    map: { land: '#dadad8', park: '#cfcfcd', water: '#a9aaab', building: '#cdcdcb', road: '#ffffff', minor: '#ececea', casing: '#9d9d9b', rail: '#b5b5b3', label: '#4a4a48' },
    ui: { surface: '#f4f4f2', text: '#141413', muted: '#555553', line: '#141413', radius: '0px' },
    bikes: '#9e0b45', docks: '#1b4fc0', bicing: '#8c6bb8', ambici: '#4a8560', off: '#8b8b89',
  },
};
