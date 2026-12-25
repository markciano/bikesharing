# Data model

This document describes how the project organizes its data on AMBici and Bicing, the two public bike sharing systems of the Barcelona area: which tables exist, what a row of each one means and how they relate. The model gives both systems the same structure, so that one query can compare them.

The tables follow the medallion architecture, which refines the data in three layers:

- **Bronze:** the raw data, exactly as each source publishes it. It is stored as files, with no tables, so it has no model of its own.
- **Silver:** the clean data, in one model shared by both systems.
- **Gold:** the tables that answer the project's questions, calculated from silver. The public page is built from this layer.

Silver and gold use dimensional modelling, Kimball's method. **Facts** hold what is measured, such as the bikes at a station, and **dimensions** describe it: when, where and in which system. The **grain** of a table is what one of its rows represents.

This document gives the overall view. Three others hold the detail:

- **Each table:** its worksheet, linked from [Tables](#tables), lists its columns, their sources and the rules that build them.
- **Data checks:** the [data quality catalog](data-quality.md).
- **Storage and maintenance:** the [lakehouse catalog](lakehouse.md).

The reasons for this design are in [d005](designs/d005-data-model.md), and those for the layers in [ADR-0018](decisions/0018-medallion-architecture.md).

## Questions

The model is built to answer the project's [eight questions](designs/d002-requirements.md#guiding-questions). Each one needs a different calculation, and that decides which tables exist.

| Question | How the model answers it | Answered from |
|---|---|---|
| Q1. How many bikes and free docks does each station have now, by type? | The latest count of each station | `latest_station_count`; the stock by vehicle type for the split |
| Q2. Do the feeds arrive on time and complete? | The minutes with a capture, the age of its data, and the counts that are inconsistent or frozen | `fct_system_capture` |
| Q3. When is a station full or empty, and for how long? | Consecutive counts with no bikes, or with no free docks, form an episode | `fct_episode` |
| Q4. How many trips are there per day? | Each drop in a station's bikes between two counts is a departure. The total is a minimum, since a departure and an arrival between two counts cancel out | Stock movements |
| Q5. What share of the fleet is in use? | The day's estimated fleet minus the vehicles at stations. The estimate is the most vehicles seen at stations in one capture of that day | `fct_system_capture`, `fct_daily_fleet` |
| Q6. Which stations are used most and least? | The departures and arrivals of each station per day | Stock movements |
| Q7. Which stations lose or gain bikes at each time of day? | Arrivals minus departures per time band | Stock movements |
| Q8. How does the station network change? | The history of each station's name, capacity and location | `dim_station` |

TODO(T060.3): build the stock by vehicle type and the stock movements. Until then, Q4, Q6 and Q7 have no answer, and Q1 has no split by type.

## Tables

These are the tables of the model. The name of each one links to its worksheet.

### Silver

Silver holds one central fact, `station_stock`, and the dimensions that describe it. Every table of gold is calculated from them.

| Table | Type | What it holds | One row per |
|---|---|---|---|
| [`station_stock`](data-model/station-stock.md) | Fact | The bikes and docks counted at every station | Station and capture |
| [`dim_station`](data-model/dim-station.md) | Dimension | The stations, with the history of their attributes | Station and version |
| [`dim_system`](data-model/dim-system.md) | Dimension | The two systems, AMBici and Bicing | System |
| [`dim_date`](data-model/dim-date.md) | Dimension | The calendar days, in Barcelona's local time | Day |
| [`dim_time_of_day`](data-model/dim-time-of-day.md) | Dimension | The minutes of a day, in Barcelona's local time | Minute |
| [`plus_p_list`](data-model/plus-p-list.md) | Reference data | The AMBici stations where a bike can be left beside the docks when they are full | Station |

TODO(T060.3): add the stock by vehicle type, the stock movements and the vehicle type dimension. They are designed but not built, so they have no table name or worksheet yet.

### Gold

Each table of gold is prepared for one or two questions, so that answering them does not mean reading every count again.

| Table | Type | What it holds | One row per | Question |
|---|---|---|---|---|
| [`latest_station_count`](data-model/latest-station-count.md) | Current state | The last count of each station | Station | Q1 |
| [`published_station_count`](data-model/published-station-count.md) | Current state (view) | The last count with the station's name, position and capacity, as the public page reads it | Station | Q1 |
| [`fct_system_capture`](data-model/fct-system-capture.md) | Fact | The totals of all the stations of a system in a capture | System and capture | Q2, Q5 |
| [`fct_episode`](data-model/fct-episode.md) | Fact | The periods in which a station was empty or full | Station, episode type and start | Q3 |
| [`fct_daily_fleet`](data-model/fct-daily-fleet.md) | Fact | The estimated fleet of each day and its moment of most use | System and day | Q5 |
| [`latest_fleet_use`](data-model/latest-fleet-use.md) | Fact (view) | The share of the fleet in use during the latest complete day | System and capture | Q5 |

### Other tables

The lakehouse also has two control tables, `processed_objects` and `computed_days`, where the pipeline records what it has already processed. They hold no data about the bikes, so they are not part of the model: the [lakehouse catalog](lakehouse.md#tables) describes them.

## Business processes

A business process is an activity that the model measures, and each one has its own fact table in silver. The model treats the stations as an inventory, like the stock of a chain of shops: each station is a shop, its bikes are the stock, and each capture is a stock count.

| Process | What it measures | One row per | Fact table |
|---|---|---|---|
| Station stock | The bikes and free docks at each station | Station and capture | `station_stock` |
| Stock by vehicle type | The bikes of each type at each station | Station, capture and vehicle type | Not built yet |
| Stock movements | The bikes that left or arrived between two consecutive counts | Station and pair of consecutive counts with a change | Not built yet |

No process follows a single bike, because the ID of a bike changes after each trip. That is why trips are deduced from the counts.

### Why there are three facts

The three share most of their dimensions, but none of them replaces another:

- **Stock and movements add up differently.** Ten bikes counted in two successive minutes are still ten bikes, so the stock cannot be added up over time (it is semi-additive). Departures can: those of each minute add up to those of the day (they are additive).
- **The stock by type does not give the total.** The types a station publishes do not always add up to its number of bikes, so the model keeps both figures as published.

### Why every capture is a row

`station_stock` adds a row for every station in every capture, even if nothing has changed. A minute without rows therefore means that the capture is missing, not that the station stayed the same. The repeated values take little space, because the storage format compresses them.

### Sources

The model reads only these sources (**RDM2**):

| Source | System | What the model takes from it |
|---|---|---|
| `station_status` | Both | The counts of the three processes |
| `station_information` | Both | The attributes of each station |
| `vehicle_types` | Both | The types of vehicle. TODO(T060.3): read it |
| `system_regions` | AMBici | The municipality of each station. TODO(T060.6): read it |
| Status archive | Bicing | The station stock from December 2025 until the first full day of real-time capture. TODO(T060.4): load it |

The stock by vehicle type and the stock movements use real-time captures only.

## Dimensions

Dimensions hold the attributes that filter and group the facts. They are conformed: every fact that needs a dimension uses the same table, so the results of two facts can be compared.

| Dimension | Attributes | History |
|---|---|---|
| Date (`dim_date`) | Weekday, weekend, holiday and length of the day | None: they never change |
| Time of day (`dim_time_of_day`) | Hour and minute | None: they never change |
| System (`dim_system`) | Name of the system | None: it never changes |
| Station (`dim_station`) | Name, position, capacity and whether it has +P parking. TODO(T060.6): add post code, municipality, district and neighbourhood | Every version is kept |
| Vehicle type | Name, form factor and propulsion. TODO(T060.3): build it | Not decided yet |

These choices shape them:

- **Date and time of day are separate,** because some questions group by day and others by hour. Both are in Barcelona's local time, and the exact UTC instant stays in the fact.
- **System is a dimension of its own,** not an attribute of the station. Every question compares the two systems, and whether a capture is late or incomplete depends on the system, not on a station.
- **Station keeps its history** (a slowly changing dimension of type 2). Each change adds a version with its validity period, so a count is always read with the station as it was at that moment.
- **The geography of a station is part of its row.** Post code, municipality, district and neighbourhood have no tables of their own, so a query needs no extra joins.
- **Vehicle types are compared by propulsion,** mechanical or electric, because each system has its own type IDs.
- **The state of a station is not a dimension.** Whether it is installed, rents or accepts returns can change in any capture, so those flags stay in the fact.

## Relationships

### Bus matrix

The bus matrix shows which dimensions each process uses. Two processes can be combined in one query through the dimensions they share, which Kimball calls drill-across.

| Process | Date | Time of day | System | Station | Vehicle type |
|---|---|---|---|---|---|
| Station stock | ✓ | ✓ | ✓ | ✓ | |
| Stock by vehicle type | ✓ | ✓ | ✓ | ✓ | ✓ |
| Stock movements | ✓ | ✓ | ✓ | ✓ | |

For example, station stock and stock movements share `dim_date`, `dim_time_of_day`, `dim_system` and `dim_station`, so a query can set the departures of a station beside the time it was out of service. That is why neither fact has a column added to mark a lack of service or a frozen count (**RDM1**).

### Star schemas

Each process has a star: its fact in the centre, linked to its dimensions. The fact is white, and each dimension keeps its colour in every star. Each box gives the name of the process or dimension and, if it is built, its table.

The tables of gold have no star of their own, because they are calculated from the station stock and use its dimensions.

#### Station stock

```mermaid
%%{init: {"themeVariables": {"relationLabelBackground": "#f5f5f5", "relationLabelColor": "#000000"}}}%%
erDiagram
    dim_date ||--o{ station_stock : "day of"
    dim_time_of_day ||--o{ station_stock : "minute of"
    dim_system ||--o{ station_stock : "operated by"
    dim_station ||--o{ station_stock : "counted at"
    station_stock["Station stock (station_stock)"]
    dim_date["Date (dim_date)"]
    dim_time_of_day["Time of day (dim_time_of_day)"]
    dim_system["System (dim_system)"]
    dim_station["Station (dim_station)"]
    classDef fact fill:#ffffff,stroke:#424242,color:#000
    classDef date fill:#bbdefb,stroke:#1565c0,color:#000
    classDef time fill:#c8e6c9,stroke:#2e7d32,color:#000
    classDef system fill:#e1bee7,stroke:#6a1b9a,color:#000
    classDef station fill:#ffcdd2,stroke:#c62828,color:#000
    class station_stock fact
    class dim_date date
    class dim_time_of_day time
    class dim_system system
    class dim_station station
```

#### Stock by vehicle type

```mermaid
%%{init: {"themeVariables": {"relationLabelBackground": "#f5f5f5", "relationLabelColor": "#000000"}}}%%
erDiagram
    dim_date ||--o{ STOCK_BY_VEHICLE_TYPE : "day of"
    dim_time_of_day ||--o{ STOCK_BY_VEHICLE_TYPE : "minute of"
    dim_system ||--o{ STOCK_BY_VEHICLE_TYPE : "operated by"
    dim_station ||--o{ STOCK_BY_VEHICLE_TYPE : "counted at"
    VEHICLE_TYPE ||--o{ STOCK_BY_VEHICLE_TYPE : "of type"
    STOCK_BY_VEHICLE_TYPE["Stock by vehicle type"]
    dim_date["Date (dim_date)"]
    dim_time_of_day["Time of day (dim_time_of_day)"]
    dim_system["System (dim_system)"]
    dim_station["Station (dim_station)"]
    VEHICLE_TYPE["Vehicle type"]
    classDef fact fill:#ffffff,stroke:#424242,color:#000
    classDef date fill:#bbdefb,stroke:#1565c0,color:#000
    classDef time fill:#c8e6c9,stroke:#2e7d32,color:#000
    classDef system fill:#e1bee7,stroke:#6a1b9a,color:#000
    classDef station fill:#ffcdd2,stroke:#c62828,color:#000
    classDef vehicle fill:#fff9c4,stroke:#f9a825,color:#000
    class STOCK_BY_VEHICLE_TYPE fact
    class dim_date date
    class dim_time_of_day time
    class dim_system system
    class dim_station station
    class VEHICLE_TYPE vehicle
```

#### Stock movements

```mermaid
%%{init: {"themeVariables": {"relationLabelBackground": "#f5f5f5", "relationLabelColor": "#000000"}}}%%
erDiagram
    dim_date ||--o{ STOCK_MOVEMENTS : "day of"
    dim_time_of_day ||--o{ STOCK_MOVEMENTS : "minute of"
    dim_system ||--o{ STOCK_MOVEMENTS : "operated by"
    dim_station ||--o{ STOCK_MOVEMENTS : "moved at"
    STOCK_MOVEMENTS["Stock movements"]
    dim_date["Date (dim_date)"]
    dim_time_of_day["Time of day (dim_time_of_day)"]
    dim_system["System (dim_system)"]
    dim_station["Station (dim_station)"]
    classDef fact fill:#ffffff,stroke:#424242,color:#000
    classDef date fill:#bbdefb,stroke:#1565c0,color:#000
    classDef time fill:#c8e6c9,stroke:#2e7d32,color:#000
    classDef system fill:#e1bee7,stroke:#6a1b9a,color:#000
    classDef station fill:#ffcdd2,stroke:#c62828,color:#000
    class STOCK_MOVEMENTS fact
    class dim_date date
    class dim_time_of_day time
    class dim_system system
    class dim_station station
```

## Data contract

The rules of silver and gold that the model's design sets, in two classes ([d005 › D29](designs/d005-data-model.md#d29-data-contract-of-the-model)). Each rule cites the decision it applies, and the test that checks it cites the rule's ID.

| Class | Prefix | What it states | Verified by | Where it lives |
|---|---|---|---|---|
| Transformation spec | `TR` | How a table or a value is built | Tests in CI | A rule on several tables here; a rule on one table in its worksheet, under Mapping |
| Documentation item | `RDM` | What the model's documents hold | Inspection | Here |

- **Elsewhere:** a column's type, nullability and accepted values are its schema, in its table's worksheet ([d007 › #1](designs/d007-pipeline-design.md#22-decision-summary)); the rules checked on real data in every run and the quality indicators are in the quality catalog, [data-quality.md](data-quality.md).
- **IDs** are flat, with one prefix per class, and never reused; a rule keeps its ID when it moves.
- **One behaviour per rule,** so each is a table rule or a column rule; a rule split in two keeps its ID in its table part, and its column part takes the next free ID of its class.
- **Until its table or column is built,** a rule on one table stays here, and the slice that builds it moves the rule to the worksheet: a rule on the whole table to Table rules, a transformation to the column's Rule, a rule on nullability or accepted values to the column's schema ([d007 › #1](designs/d007-pipeline-design.md#22-decision-summary)).

### `station_stock`

The rules on `station_stock` alone, TR1 to TR11, TR53 and TR55, are in its worksheet, [station-stock.md](data-model/station-stock.md).

- **TR12** When occupancy is computed over one or more counts, the model shall divide the sum of `num_vehicles_available` by the sum of `num_vehicles_available` and `num_docks_available`, over the counts whose `num_vehicles_available` is not null ([d005 › D17](designs/d005-data-model.md#d17-occupancy)).
- **TR13** If none of the counts that occupancy is computed over has a `num_vehicles_available`, then the model shall give null as the occupancy ([d005 › D16](designs/d005-data-model.md#d16-vehicles-at-an-out-of-service-station), [D17](designs/d005-data-model.md#d17-occupancy)).

### Stock by vehicle type

- **TR14** The stock by vehicle type shall take its rows from real-time capture only, never from the archive ([d005 › D3](designs/d005-data-model.md#d3-feeds-that-enter-the-model), [D4](designs/d005-data-model.md#d4-business-processes-and-the-grain-of-the-stock)).
- **TR15** In each capture, the stock by vehicle type shall hold a row for every station the capture lists and every vehicle type that its system publishes in the latest `vehicle_types` response captured at or before that capture and that some station of the system has listed in `vehicle_types_available` at or before it ([d005 › D20](designs/d005-data-model.md#d20-zero-counts-in-the-stock-by-vehicle-type)).
- **TR16** If a station's `vehicle_types_available` omits a type that TR15 requires, then the stock by vehicle type shall store 0 as that type's `num_vehicles_available` ([d005 › D20](designs/d005-data-model.md#d20-zero-counts-in-the-stock-by-vehicle-type)). TODO(T060.3): move to the stock by vehicle type's worksheet.
- **TR17** In each row that TR15 requires, the stock by vehicle type shall store the `count` of the type's entry in the station's `vehicle_types_available` as `num_vehicles_available` ([d005 › D14](designs/d005-data-model.md#d14-vocabulary-of-the-measures), [D20](designs/d005-data-model.md#d20-zero-counts-in-the-stock-by-vehicle-type)). TODO(T060.3): move to the stock by vehicle type's worksheet.
- **TR18** While a Bicing station is out of service, the stock by vehicle type shall keep the station's rows and store null as their `num_vehicles_available`, in place of the values of TR16 and TR17 ([d005 › D16](designs/d005-data-model.md#d16-vehicles-at-an-out-of-service-station)).
- **TR19** The stock by vehicle type shall keep each type's count as published, even when a station's types do not add up to its `num_vehicles_available` in `station_stock` ([d005 › D21](designs/d005-data-model.md#d21-per-type-counts-that-do-not-add-up-to-the-stations)).

### Stock movements

- **TR20** The stock movements shall pair only the real-time counts of `station_stock`, never its archive rows ([d005 › D3](designs/d005-data-model.md#d3-feeds-that-enter-the-model), [D23](designs/d005-data-model.md#d23-movements-across-gaps-in-capture)).
- **TR21** The stock movements shall take two real-time counts of a station as consecutive when no other real-time count of the station lies between them, however far apart they are ([d005 › D23](designs/d005-data-model.md#d23-movements-across-gaps-in-capture)).
- **TR22** The stock movements shall take the vehicles at a station as `num_vehicles_available` plus `num_vehicles_disabled` in Bicing, and `num_vehicles_available` in AMBici ([d005 › D22](designs/d005-data-model.md#d22-departures-and-arrivals)).
- **TR23** When the vehicles at a station drop between two consecutive counts with `is_renting` true in both, the stock movements shall store the drop as `departures` ([d005 › D22](designs/d005-data-model.md#d22-departures-and-arrivals), [D24](designs/d005-data-model.md#d24-movements-at-an-out-of-service-station)).
- **TR24** When the vehicles at a station rise between two consecutive counts with `is_returning` true in both, the stock movements shall store the rise as `arrivals` ([d005 › D22](designs/d005-data-model.md#d22-departures-and-arrivals), [D24](designs/d005-data-model.md#d24-movements-at-an-out-of-service-station)).
- **TR25** If the vehicles drop while `is_renting` is false in either count, or rise while `is_returning` is false in either count, then the stock movements shall add no row for that pair ([d005 › D24](designs/d005-data-model.md#d24-movements-at-an-out-of-service-station)).
- **TR26** Each row of the stock movements shall keep the capture time of both of its counts ([d005 › D23](designs/d005-data-model.md#d23-movements-across-gaps-in-capture)). TODO(T060.3): move to the stock movements' worksheet.
- **TR27** Each row of the stock movements shall fall on the date and time of day of its later count ([d005 › D23](designs/d005-data-model.md#d23-movements-across-gaps-in-capture)).

### Dimensions

The rules on one dimension alone are in its worksheet: TR57 to TR61 in [dim-date.md](data-model/dim-date.md), TR62 in [dim-time-of-day.md](data-model/dim-time-of-day.md), TR63 in [dim-system.md](data-model/dim-system.md), TR28, TR30 to TR32, TR44 and TR64 to TR67 in [dim-station.md](data-model/dim-station.md), and TR45, TR46 and TR68 in [plus-p-list.md](data-model/plus-p-list.md).

- **TR29** `dim_station` shall hold post code, municipality, district and neighbourhood as attributes of the station, with no table of their own ([d005 › D5](designs/d005-data-model.md#d5-conformed-dimensions), [D10](designs/d005-data-model.md#d10-barcelona-district-and-neighbourhood)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR56** An inferred member of `dim_station` shall take Barcelona as its municipality ([d005 › D30](designs/d005-data-model.md#d30-archive-stations-with-no-attributes)). TODO(T060.6): move to the worksheet of `dim_station`, and decide the municipality of an inferred AMBici station, which [d016 › R3](designs/d016-station-stock-and-dimensions.md#counts-of-a-station) can create and which may lie outside Barcelona.
- **TR33** `dim_station` shall take AMBici's post code from ICGC's reverse geocoder, as the post code of the address nearest to the station ([d005 › D6](designs/d005-data-model.md#d6-ambicis-post-code)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR34** `dim_station` shall left-pad Bicing's `post_code` with zeros to 5 digits, and take a missing one from ICGC as in TR33 ([d005 › D6](designs/d005-data-model.md#d6-ambicis-post-code)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR35** `dim_station` shall take a station's municipality from AMBici's region, matched to ICGC's name without its leading article, except the region "AMB"; as Barcelona for every Bicing station; and otherwise as the ICGC municipality that contains its coordinates ([d005 › D9](designs/d005-data-model.md#d9-station-municipality)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR36** `dim_station` shall take each municipality's code and name from ICGC's boundaries, as `CODIMUNI` and `NOMMUNI` ([d005 › D9](designs/d005-data-model.md#d9-station-municipality)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR37** `dim_station` shall keep, besides each station's municipality, the ICGC municipality that contains its coordinates ([d005 › D9](designs/d005-data-model.md#d9-station-municipality)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR38** `dim_station` shall give every station in Barcelona, except an inferred member (TR30), the neighbourhood whose City Council boundary contains its coordinates, and the district that neighbourhood belongs to ([d005 › D10](designs/d005-data-model.md#d10-barcelona-district-and-neighbourhood), [D30](designs/d005-data-model.md#d30-archive-stations-with-no-attributes)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR39** `dim_station` shall keep Bicing's `cross_street` as published, split into district and neighbourhood codes ([d005 › D10](designs/d005-data-model.md#d10-barcelona-district-and-neighbourhood)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR40** Each row of the review table shall hold the values its check compared ([d005 › D5](designs/d005-data-model.md#d5-conformed-dimensions)). TODO(T060.6): move to the review table's worksheet.
- **TR41** `dim_station` shall store `Not applicable` as district and neighbourhood of a station outside Barcelona ([d005 › D10](designs/d005-data-model.md#d10-barcelona-district-and-neighbourhood), [D13](designs/d005-data-model.md#d13-model-labels)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR42** `dim_station` shall name municipalities, districts and neighbourhoods in their official form, as ICGC and the City Council publish it, with a leading article in lower case ([d005 › D11](designs/d005-data-model.md#d11-place-names)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR43** `dim_station` shall keep a sorting form of each place name, with the leading article moved to the end: ICGC's `NOMMUNIIND` for municipalities, and the same rule for districts and neighbourhoods ([d005 › D11](designs/d005-data-model.md#d11-place-names)). TODO(T060.6): move to the worksheet of `dim_station`.
- **TR47** The vehicle type dimension shall hold one row per vehicle type each system publishes ([d005 › D8](designs/d005-data-model.md#d8-vehicle-propulsion)).
- **TR48** The vehicle type dimension shall keep each type's `vehicle_type_id`, name and `form_factor` as published ([d005 › D8](designs/d005-data-model.md#d8-vehicle-propulsion)). TODO(T060.3): move to the vehicle type dimension's worksheet.
- **TR49** The vehicle type dimension shall derive propulsion from `propulsion_type`: `human` as `Mechanical`, `electric_assist` as `Electric` ([d005 › D8](designs/d005-data-model.md#d8-vehicle-propulsion)). TODO(T060.3): move to the vehicle type dimension's worksheet.
- **TR50** The model shall define its own values only from this table, the ones the public page translates ([d005 › D13](designs/d005-data-model.md#d13-model-labels), [D30](designs/d005-data-model.md#d30-archive-stations-with-no-attributes), [d016 › Model documents](designs/d016-station-stock-and-dimensions.md#model-documents)).

  | Value | Table | Column | Meaning |
  |---|---|---|---|
  | `Mechanical`, `Electric` | Vehicle type | Propulsion | The vehicle has no motor, or has electric assist (TR49) |
  | `Not applicable` | [`dim_station`](data-model/dim-station.md) | District, neighbourhood | The station lies outside Barcelona (TR41) |
  | `Unknown` | [`dim_station`](data-model/dim-station.md) | `name` | The station's attributes have not arrived (TR31) |
  | `Empty`, `Full` | [`fct_episode`](data-model/fct-episode.md) | `episode_type` | The station had no vehicles, or no free docks |

- **TR51** Every fact row shall keep its UTC instant and reference the date and time-of-day dimensions by the local date and minute of that instant in `Europe/Madrid` ([d005 › D33](designs/d005-data-model.md#d33-local-calendar-keys)).

### Drill-across, service and timeliness

- **TR52** The model shall measure a station's service from `station_stock`, as the share of its counts with `is_renting` true and the share with `is_returning` true ([d005 › D25](designs/d005-data-model.md#d25-lack-of-service-and-frozen-counts)).
- **TR54** The model shall take no AMBici count as frozen, since AMBici's `last_reported` is the feed time ([d005 › D19](designs/d005-data-model.md#d19-last-reported-time-in-the-stock), [D25](designs/d005-data-model.md#d25-lack-of-service-and-frozen-counts)).
- **TR69** The model shall take a Bicing count as frozen when its `last_reported` is more than 1 h older than its `captured_at`, judging each count on its own ([d016 › D2](designs/d016-station-stock-and-dimensions.md#d2-frozen-count)).

### Model as a whole

- **RDM3** Each table of silver and gold shall have a worksheet that names the business process or conformed dimension of the bus matrix it belongs to, or the one it serves as reference data or as the review table ([d005 › D1](designs/d005-data-model.md#d1-one-model-over-one-bus-matrix), [D5](designs/d005-data-model.md#d5-conformed-dimensions), [D18](designs/d005-data-model.md#d18-ambicis-p-stations), [D28](designs/d005-data-model.md#d28-source-field-dictionary-and-detailed-design-per-table)).
- **RDM4** Each gold table's worksheet shall name the guiding question the table answers and the business process it reads, the one that [Business processes](#business-processes) maps to that question ([d005 › D27](designs/d005-data-model.md#d27-gold-per-question), [D28](designs/d005-data-model.md#d28-source-field-dictionary-and-detailed-design-per-table)).
- **RDM5** Each column of silver and gold shall have a row in its table's worksheet, with its description, type, nullability, accepted values, source field in AMBici and in Bicing, and transformation spec, citing the decision it applies, and, for a measure of a fact, its additivity ([d005 › D28](designs/d005-data-model.md#d28-source-field-dictionary-and-detailed-design-per-table), [d007 › #1](designs/d007-pipeline-design.md#22-decision-summary)).
- **RDM6** Each source field the model reads shall have an entry in the Fields of its feed in the source card, with a link to its definition in the GBFS version the source publishes and the values observed ([d005 › D28](designs/d005-data-model.md#d28-source-field-dictionary-and-detailed-design-per-table)).
