# ---------------------------------------------------------------------------
# build_crossing_block.R
# Pure builder: accession list + seedlot map + params -> crossing-block tibble
# matching the "Crossing_block_experiment_templ" tab, plus a writer.
# ---------------------------------------------------------------------------
library(tidyverse)
here::i_am("code/build_crossing_block.R")
source(here::here("code", "nomenclature.R"))

# Column order required by the T3 "Upload Existing Trial" template.
CROSSING_BLOCK_COLS <- c(
  "trial_name", "breeding_program", "location", "year", "design_type",
  "description", "trial_type", "trial_stock_type", "planting_date",
  "plot_name", "accession_name", "plot_number", "block_number",
  "seedlot_name", "num_seed_per_plot"
)

# Build the crossing-block tibble. There is ONE PLOT PER SEEDLOT, replicated
# `number_of_plots` times: an accession represented by several seedlots gets a
# plot for each, and each seedlot row can ask for more than one plot. Every plot
# gets a distinct plot_name, so plot numbers are assigned after the expansion.
#   accessions : tibble with column `accession_name` (defines which accessions
#                and their order; duplicates are collapsed)
#   seedlots   : tibble with columns `accession_name`, `seedlot_name`, and
#                optionally `number_of_plots` (one row per seedlot; may have
#                several rows for the same accession). Missing/blank/<1
#                `number_of_plots` defaults to 1.
#   params     : named list from config/params.yml
build_crossing_block <- function(accessions, seedlots, params) {
  sl <- seedlots |> select(accession_name, seedlot_name,
                           any_of("number_of_plots"))
  if (!"number_of_plots" %in% names(sl)) sl$number_of_plots <- 1L

  accessions |>
    distinct(accession_name) |>
    left_join(sl, by = "accession_name", relationship = "one-to-many") |>
    mutate(number_of_plots = dplyr::coalesce(
             suppressWarnings(as.integer(number_of_plots)), 1L),
           number_of_plots = pmax(number_of_plots, 1L)) |>
    tidyr::uncount(number_of_plots) |>
    mutate(plot_number = row_number(),
           block_number = 1L) |>
    transmute(
      trial_name       = params$trial_name,
      breeding_program = params$breeding_program,
      location         = params$location,
      year             = params$year,
      design_type      = params$design_type,
      description      = params$description,
      trial_type       = params$trial_type,
      trial_stock_type = params$trial_stock_type,
      # Written to .xlsx as a text cell (see write_crossing_block), so Excel
      # keeps it as YYYY-MM-DD text and does not mutate it to e.g. 6/29/26.
      planting_date    = params$planting_date,
      plot_name        = make_plot_name(params$trial_name, accession_name,
                                        plot_number),
      accession_name   = accession_name,
      plot_number      = plot_number,
      block_number     = block_number,
      seedlot_name     = seedlot_name,
      num_seed_per_plot = params$num_seed_per_plot
    ) |>
    select(all_of(CROSSING_BLOCK_COLS))
}

# Write the crossing-block file to output/ and return its path. Written as
# .xlsx (T3's "Upload Existing Trial" expects xls/xlsx here); planting_date is a
# character string, so writexl stores it as a text cell and Excel will not
# mutate it into e.g. 6/29/26. Named {trial_name}_upload.xlsx.
write_crossing_block <- function(crossing_block, params,
                                 dir = here::here("output")) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  path <- file.path(dir, paste0(params$trial_name, "_upload.xlsx"))
  writexl::write_xlsx(crossing_block, path)
  path
}
