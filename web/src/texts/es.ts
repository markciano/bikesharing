/** Every text of the page in Spanish, those that only a screen reader says included. */
import type { System } from "../data/station-file.ts";

/** A `when` is a time, or a weekday, date and time, as `data/times.ts` writes them. */
export const ES = {
  locale: "es-ES",

  title: "bikesharing",
  description: "Las bicis compartidas de Barcelona y su área metropolitana",

  titleBox: {
    dataTime: (when: string) => `Datos del ${when}`,
    systemDataTime: (system: System, when: string) => `${system}: ${when}`,
    loading: "Cargando estaciones…",
    failed: "No se han podido cargar las estaciones",
    mapUnavailable: "Lo sentimos, tu navegador no puede mostrar el mapa",
    contact: "Contacto",
  },

  viewSwitch: {
    stations: "Estaciones",
    availability: "Disponibilidad",
  },

  legend: {
    full: "Llena",
    empty: "Vacía",
    outOfService: "Fuera de servicio",
  },

  /** They go around the names of the sources, which are links. */
  credits: {
    data: "Datos:",
    and: "y",
    map: "Mapa:",
  },

  card: {
    bikes: "Bicis",
    docks: "Huecos",
    capacity: "Capacidad",
    outOfService: "Fuera de servicio",
    noDataSince: (when: string) => `Sin datos desde el ${when}`,
    plusP: "Estación +P",
    frozenCount: "El recuento lleva tiempo sin cambiar y puede no ser correcto",
    unavailableDocks: (count: number, system: System) =>
      count === 1
        ? `1 plaza no disponible, según ${system}`
        : `${count} plazas no disponibles, según ${system}`,
    moreThanCapacity: (system: System) => `Más bicis y huecos que plazas, según ${system}`,
    // In Spanish, only the hour of one o'clock is singular: "la 01:15h", "las 13:15h".
    dataTime: (when: string) => `Datos de ${when.startsWith("01:") ? "la" : "las"} ${when}`,
    lateDataTime: (when: string) => `Datos del ${when}`,
  },

  screenReader: {
    map: "Mapa de las estaciones",
    viewSwitch: "Vista del mapa",
    titleBox: "Sobre esta página",
    credits: "Créditos",
    close: "Cerrar",
    upToDate: "Datos al día",
    late: "Datos atrasados",
  },
};

/** What the file of any other language has to hold. */
export type Texts = typeof ES;
