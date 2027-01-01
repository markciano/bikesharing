/** Draws the metro, FGC and Rodalies stations with the logo of their network, to help the visitor find their way. */
import type { ExpressionSpecification, Map as MapLibreMap } from "maplibre-gl";
import { TOKENS } from "../tokens.ts";

// The base map's tiles do not tell who runs a station, so those of FGC are listed by their name in the tiles.
const FGC = [
  // Tagged there as metro.
  "Almeda",
  "Avinguda Tibidabo",
  "Barcelona-Plaça Catalunya",
  "Barcelona-Plaça Espanya",
  "Cornellà Riera",
  "Gornal",
  "Gràcia",
  "Ildefons Cerdà",
  "La Bonanova",
  "Les Tres Torres",
  "Magòria-La Campana",
  "Molí Nou | Ciutat Cooperativa",
  "Muntaner",
  "Pàdua",
  "Plaça Molina",
  "Provença",
  "Reina Elisenda",
  "Sant Boi",
  "Sant Gervasi",
  "Sant Josep",
  "Sarrià",
  "el Putxet",
  // Tagged there as train.
  "Abrera",
  "Baixador de Vallvidrera",
  "Bellaterra",
  "Can Feu | Gràcia",
  "Can Ros",
  "Carretera de les Aigües",
  "Colònia Güell",
  "Hospital General",
  "La Creu Alta",
  "La Floresta",
  "Les Fonts",
  "Les Planes",
  "Martorell - Vila | Castellbisbal",
  "Martorell Enllaç",
  "Mira-sol",
  "Olesa de Montserrat",
  "Pallejà",
  "Gelida Inferior",
  "Gelida Superior",
  "Peu del Funicular",
  "Quatre Camins",
  "Rubí Centre",
  "Sabadell Parc del Nord",
  "Sabadell Plaça Major",
  "Sant Andreu de la Barca",
  "Sant Cugat Centre",
  "Sant Esteve Sesrovires",
  "Sant Joan",
  "Sant Quirze",
  "Sant Vicenç dels Horts",
  "Santa Coloma de Cervelló",
  "Terrassa Rambla",
  "Universitat Autònoma",
  "Valldoreix",
  "Vallparadís Universitat",
  "Vallvidrera Inferior",
  "Vallvidrera Superior",
  "Volpelleres",
  "el Palau",
];
// Tagged as train, but part of the metro.
const METRO = ["Aeroport T1", "Aeroport T2"];
// Tagged as train, but of no network: funiculars and park trains.
const NO_NETWORK = ["Can Mercader", "Parc de Montjuïc", "Plaça del Funicular", "Tibidabo", "Tren de l'Oreneta"];
// A metro station and a funicular share this name; only the one tagged as train is left out.
const METRO_AND_FUNICULAR = "Paral·lel";

// Pixels of the logo's file per pixel on the map.
const LOGO_RATIO = 3;

const named = (names: string[]): ExpressionSpecification => ["in", ["get", "name"], ["literal", names]];
const IS_SUBWAY: ExpressionSpecification = ["==", ["get", "subclass"], "subway"];

const byNetwork = <T extends string | number>(metro: T, fgc: T, rodalies: T): ExpressionSpecification => [
  "case",
  named(FGC),
  fgc,
  ["any", IS_SUBWAY, named(METRO)],
  metro,
  rodalies,
];

// Returns the name of the logo's image, or an empty one, which draws no image, if the logo does not load.
async function addLogo(
  map: MapLibreMap,
  styleReady: () => Promise<void>,
  network: "metro" | "fgc" | "rodalies",
): Promise<string> {
  const name = `logo-${network}`;
  try {
    const { data } = await map.loadImage(`/logos/${network}.png`);
    await styleReady();
    map.addImage(name, data, { pixelRatio: LOGO_RATIO });
    return name;
  } catch {
    return "";
  }
}

/**
 * Loads the logos and adds the layer under those of the bike stations.
 * `styleReady` resolves when the map accepts images and layers.
 */
export async function addTransitStations(map: MapLibreMap, styleReady: () => Promise<void>): Promise<void> {
  const [metro, fgc, rodalies] = await Promise.all([
    addLogo(map, styleReady, "metro"),
    addLogo(map, styleReady, "fgc"),
    addLogo(map, styleReady, "rodalies"),
  ]);
  // Again, since the map can lose its style between one logo and the next.
  await styleReady();
  map.addLayer(
    {
      id: "transit-stations",
      type: "symbol",
      source: "openmaptiles",
      "source-layer": "poi",
      minzoom: 14,
      filter: [
        "all",
        ["==", ["get", "class"], "railway"],
        ["match", ["get", "subclass"], ["subway", "station", "halt"], true, false],
        ["!", named(NO_NETWORK)],
        ["any", IS_SUBWAY, ["!=", ["get", "name"], METRO_AND_FUNICULAR]],
      ],
      layout: {
        "icon-image": byNetwork(metro, fgc, rodalies),
        // The tiles repeat some stations: where two would overlap, only one is drawn, the metro first.
        "symbol-sort-key": ["+", ["get", "rank"], byNetwork(0, 1000, 1000)],
        "text-field": ["get", "name"],
        "text-font": [`${TOKENS.font} Regular`],
        "text-size": 11,
        // A name that does not fit is left out, and its logo stays.
        "text-optional": true,
        "text-anchor": "top",
        "text-offset": [0, 0.9],
        "text-max-width": 8,
        "text-padding": 8,
      },
      paint: {
        "text-color": TOKENS.map.label,
        "text-halo-color": TOKENS.map.land,
        "text-halo-width": 1.5,
      },
    },
    // The lowest layer of the bike stations.
    "selected",
  );
}
