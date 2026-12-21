{% docs __overview__ %}

# Barcelona bike sharing

## What this is

This pipeline takes the state of the stations of AMBici and Bicing, the two public bike sharing systems of the Barcelona area, cleans it, checks its quality and publishes the latest count of each station on a web page. This site documents its tables: what each one holds, where its data comes from and the SQL that builds it.

## How the data flows

Data moves through three layers, bronze, silver and gold. The colours are those of the graph.

| Colour | Layer | What it holds |
|---|---|---|
| 🟫 | Bronze | The raw data from AMBici and Bicing, as published |
| ⬛ | Silver | The same data, clean and in one format for both systems |
| 🟪 | Quality | Checks on the data that arrives, beside the main flow |
| 🟩 | Lakehouse extracts | Saved data that a run reads back |
| 🟨 | Gold | Data ready for the public page |
| 🟧 | Published file | The file that the page reads |

The lakehouse is the permanent storage. Each run saves silver and gold there, and the published file is built by reading gold back. The graph joins each table to those built from its saved data because it shows only what dbt, the tool that builds the tables, does in a run.

## How to read the graph

- **Open it** with the round button at the bottom right. The page of each table also shows its closest neighbours.
- **Follow the arrows** from left to right: each table is built from those that point to it.
- **The main flow** goes from bronze to the published file through `station_stock`, the central table of silver.
- **The purple tables** only check quality: nothing in the main flow is built from them.

## How to read the menus

**Project** and **Database** are two views of the same tables. Project follows the folders of the code; Database groups the tables by layer, as they are in the temporary database of a run, not in the lakehouse.

- **Source:** data that dbt reads but does not build.
- **Model:** a table or view that dbt builds with SQL.
- **Exposure:** a use of the data outside dbt, here the published file.
- **Data test:** a check on the data of a table in each run.

## What to keep in mind

- The file paths in the SQL of the sources belong to test data, not to production.
- The SQL also has unit tests, which run on every change to the code. They are not shown because the graph would draw them as tables.

## To know more

- [Repository](https://github.com/markciano/bikesharing): where is the code?
- [Architecture](https://github.com/markciano/bikesharing/blob/main/docs/architecture.md): how do the parts of the project fit together?
- [Data model](https://github.com/markciano/bikesharing/blob/main/docs/data-model.md): how are the tables designed?
- [Lakehouse](https://github.com/markciano/bikesharing/blob/main/docs/lakehouse.md): how is the data stored?
- [Data quality](https://github.com/markciano/bikesharing/blob/main/docs/data-quality.md): what does each quality rule, such as `DQR13`, check?

{% enddocs %}
