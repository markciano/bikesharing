// Draws the letters of the map in the typeface of the page.
// Inputs: the typeface of styles.js, linked in mockup.html, and TinySDF, which turns letters into images.
// Output: addresses that start with page-font://, from which the map loads its letters.
//
// The map cannot use the page's typeface: it asks for files with 256 drawn letters each (glyphs). The real page
// will publish them ready-made; here the browser draws them when the map asks for them.
(() => {
  // The files are protocol buffers: each field is its number and type, then its value
  const varint = (n) => { const out = []; while (n > 127) { out.push((n & 127) | 128); n >>>= 7; } out.push(n); return out; };
  const number = (field, n) => [...varint(field << 3), ...varint(n)];
  const signed = (field, n) => number(field, n < 0 ? -2 * n - 1 : 2 * n);
  const bytes = (field, data) => [...varint((field << 3) | 2), ...varint(data.length), ...data];
  const text = (field, s) => bytes(field, new TextEncoder().encode(s));

  const BASELINE = 26; // from the top of the line to the letters' baseline, about the same as in OpenFreeMap's files

  // url: page-font://<typeface and weight>/<first>-<last character>, e.g. page-font://Inter Bold/0-255
  async function glyphFile(url) {
    const [stack, range] = url.replace('page-font://', '').split('/').map(decodeURIComponent);
    const [first, last] = range.split('-').map(Number);
    const family = `"${window.STYLE.font}"`;
    const weight = /bold/i.test(stack) ? '700' : '400';
    const style = /italic/i.test(stack) ? 'italic' : 'normal';
    const codes = [];
    for (let c = first; c <= last; c++) if (c >= 32 && !(c >= 127 && c < 160)) codes.push(c); // no control characters
    const [{ default: TinySDF }] = await Promise.all([
      import('https://unpkg.com/@mapbox/tiny-sdf@2.0.6/index.js'),
      document.fonts.load(`${style} ${weight} 24px ${family}`, String.fromCharCode(...codes)),
    ]);
    // The size, margin and softness that the map expects in every file
    const sdf = new TinySDF({ fontSize: 24, buffer: 3, radius: 8, cutoff: 0.25, fontFamily: `${family}, sans-serif`, fontWeight: weight, fontStyle: style });
    const letters = codes.flatMap((code) => {
      const g = sdf.draw(String.fromCharCode(code));
      return bytes(3, [
        ...number(1, code), ...bytes(2, g.data), ...number(3, g.glyphWidth), ...number(4, g.glyphHeight),
        ...signed(5, g.glyphLeft), ...signed(6, g.glyphTop - BASELINE), ...number(7, Math.round(g.glyphAdvance)),
      ]);
    });
    return new Uint8Array(bytes(1, [...text(1, stack), ...text(2, range), ...letters])).buffer;
  }

  maplibregl.addProtocol('page-font', async ({ url }) => {
    try {
      return { data: await glyphFile(url) };
    } catch (error) {
      showError(`letras del mapa: ${error.message}`); // the map would only leave its texts out
      throw error;
    }
  });
})();
