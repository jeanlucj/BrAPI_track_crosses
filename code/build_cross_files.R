# ---------------------------------------------------------------------------
# build_cross_files.R
# Pure builders: cross list + crossing-block map -> the four downstream
# artifacts (new crosses, field crossing data, F1 progenies, F2 derived
# accessions), plus a writer that lays them all down in output/.
# ---------------------------------------------------------------------------
library(tidyverse)
here::i_am("code/build_cross_files.R")
source(here::here("code", "nomenclature.R"))

# Resolve a vector of plot_names to their accession_names using the
# crossing-block tibble (which retains the true, space-containing names).
resolve_plot_to_accession <- function(plot_names, crossing_block) {
  map <- crossing_block |>
    distinct(plot_name, accession_name) |>
    deframe()
  missing <- setdiff(plot_names, names(map))
  if (length(missing) > 0) {
    stop("These parent plot_names are not in the crossing block:\n  ",
         paste(missing, collapse = "\n  "),
         "\nCheck data/cross_list.csv against the crossing-block output.",
         call. = FALSE)
  }
  unname(map[plot_names])
}

# Assign cross_unique_id. If the column is entirely blank, generate
# ARSNY{YY}{season}{CCC} from row position; if entirely provided, keep it;
# mixing the two is an error (it would risk id collisions).
assign_cross_ids <- function(cross_list, params) {
  provided <- !(is.na(cross_list$cross_unique_id) |
                  cross_list$cross_unique_id == "")
  if (all(provided)) return(cross_list$cross_unique_id)
  if (any(provided)) {
    stop("cross_unique_id must be either all blank (auto-generated) or all ",
         "filled in — not a mix.", call. = FALSE)
  }
  make_cross_id(params$year_code, params$season, seq_len(nrow(cross_list)))
}

# --- Artifact 1: Upload_new_crosses ---------------------------------------
build_new_crosses <- function(cross_list, crossing_block, params) {
  ids <- assign_cross_ids(cross_list, params)
  female_acc <- resolve_plot_to_accession(cross_list$female_parent, crossing_block)
  male_acc   <- resolve_plot_to_accession(cross_list$male_parent, crossing_block)
  tibble(
    cross_unique_id  = ids,
    cross_combination = paste0(female_acc, "/", male_acc),
    cross_type       = cross_list$cross_type,
    female_parent    = cross_list$female_parent,
    male_parent      = cross_list$male_parent
  )
}

# --- Artifact 2: Upload_field_crossing_data -------------------------------
build_field_crossing_data <- function(new_crosses, cross_list) {
  tibble(
    cross_unique_id = new_crosses$cross_unique_id,
    number_of_seeds = as.integer(cross_list$number_of_seeds)
  )
}

# --- Artifact 3: Upload_progenies (one F1 row per seed) -------------------
build_progenies <- function(new_crosses, cross_list) {
  tibble(cross_unique_id = new_crosses$cross_unique_id,
         n_seeds = as.integer(cross_list$number_of_seeds)) |>
    mutate(seed_num = map(n_seeds, seq_len)) |>
    unnest(seed_num) |>
    transmute(cross_unique_id,
              progeny_name = make_progeny_name(cross_unique_id, seed_num))
}

# --- Artifact 4: F1 -> F2 derived accessions (num_F2_per_seed per F1) -----
build_derived <- function(progenies, new_crosses, cross_list) {
  n_f2 <- tibble(cross_unique_id = new_crosses$cross_unique_id,
                 num_F2_per_seed = as.integer(cross_list$num_F2_per_seed))
  progenies |>
    left_join(n_f2, by = "cross_unique_id") |>
    filter(!is.na(num_F2_per_seed), num_F2_per_seed > 0) |>
    mutate(acc_num = map(num_F2_per_seed, seq_len)) |>
    unnest(acc_num) |>
    transmute(
      source_name           = progeny_name,
      derived_accession_name = make_derived_name(progeny_name, acc_num),
      description           = paste0("F2 progeny derived from ", progeny_name)
    )
}

# Build the artifacts; returns a named list of tibbles. The `derived` (F2)
# artifact is only built when the cross list carries a `num_F2_per_seed` column;
# otherwise it is omitted (NULL) and no derived-accessions file is written.
build_cross_files <- function(cross_list, crossing_block, params) {
  new_crosses <- build_new_crosses(cross_list, crossing_block, params)
  progenies   <- build_progenies(new_crosses, cross_list)
  artifacts <- list(
    new_crosses         = new_crosses,
    field_crossing_data = build_field_crossing_data(new_crosses, cross_list),
    progenies           = progenies,
    derived             = NULL
  )
  if ("num_F2_per_seed" %in% names(cross_list)) {
    artifacts$derived <- build_derived(progenies, new_crosses, cross_list)
  }
  artifacts
}

# Write the artifacts to output/. The field-crossing-data, progenies, and
# derived files go out as .xlsx because their T3 GUI upload dialogs require
# xls/xlsx; new_crosses goes out as .csv. The derived (F2) file is only written
# when present. The field-crossing-data seed column is renamed to "Number of
# Seeds" (with spaces) on the way out, as the T3 "Upload Field Crossing" dialog
# requires that exact header. Returns a named vector of the paths actually
# written.
write_cross_files <- function(artifacts, params, dir = here::here("output")) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  base <- params$log_of_crosses_made_name
  paths <- c(
    new_crosses = file.path(dir, paste0(base, "_new_crosses.csv")),
    field_crossing_data = file.path(dir, paste0(base, "_field_crossing_data.xlsx")),
    progenies = file.path(dir, paste0(base, "_progenies.xlsx"))
  )
  readr::write_csv(artifacts$new_crosses, paths["new_crosses"])
  field_out <- artifacts$field_crossing_data |>
    dplyr::rename(`Number of Seeds` = number_of_seeds)
  writexl::write_xlsx(field_out, paths["field_crossing_data"])
  writexl::write_xlsx(artifacts$progenies, paths["progenies"])
  if (!is.null(artifacts$derived)) {
    paths["derived"] <- file.path(dir, paste0(base, "_F1_to_Accessions.xlsx"))
    writexl::write_xlsx(artifacts$derived, paths["derived"])
  }
  paths
}
