# The project's root folder in Grafana, which holds one folder per component with its
# dashboard, recording rules and alerts (d012, Carried-over inputs). Each component's
# folder is declared in its own file, inside this one.

resource "grafana_folder" "bikesharing" {
  title = "bikesharing"
}
