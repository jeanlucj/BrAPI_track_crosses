# ---------------------------------------------------------------------------
# stages.R
# The pipeline as named stage functions. Each stage takes plain inputs and
# RETURNS a plain object (tibble or result list), so when you call it from the
# console the result lands in the Global Environment for inspection. Stages are
# thin wrappers over the pure builders (build_*.R) and the BrAPI wrappers
# (brapi_upload.R); they hold only the orchestration glue.
#
# Two ways to use them (see EVALUATION.md):
#   • one stage at a time, assigning each result — best for evaluating; or
#   • run_crossing_block() / run_crosses() to do a whole script at once.
#
# `settings` (from load_settings()) is passed wherever the builders expect
# `params`; it is a superset list, so the builders read the same fields.
# ---------------------------------------------------------------------------
library(tidyverse)

# --- shared input reader --------------------------------------------------

# Read a required input CSV (all columns as character), resolving relative to
# the project root. If missing, point the user at the matching *_template.csv.
read_input_csv <- function(path) {
  full <- if (fs::is_absolute_path(path)) path else here::here(path)
  if (!file.exists(full)) {
    template <- sub("\\.csv$", "_template.csv", path)
    stop("Input file not found: ", path,
         "\nCopy the template to get started:  cp ", template, " ", path,
         call. = FALSE)
  }
  readr::read_csv(full, show_col_types = FALSE,
                  col_types = readr::cols(.default = readr::col_character()))
}

# ==========================================================================
# Crossing block (script-1 equivalent)
# ==========================================================================

# Read + validate the parent accession list. Returns a tibble with at least
# `accession_name` and `seedlot_name` (added as NA if absent).
read_accession_list <- function(settings) {
  accessions <- read_input_csv(settings$accession_input)
  if (!"accession_name" %in% names(accessions)) {
    stop("Accession list must have an 'accession_name' column: ",
         settings$accession_input, call. = FALSE)
  }
  if (!"seedlot_name" %in% names(accessions)) {
    accessions$seedlot_name <- NA_character_
  }
  if (!"number_of_plots" %in% names(accessions)) {
    accessions$number_of_plots <- "1"
  }
  peek(accessions, "accessions")
}

# Look up the most-recent seedlot per accession, letting a user-supplied
# `seedlot_name` override the lookup. Warns on accessions with no seedlot and
# notes where several were found. Returns a tibble keyed by accession_name.
# Assumption: one chosen seedlot per accession (recency heuristic in
# seedlots_for_accessions()); override always wins.
resolve_seedlots <- function(conn, accessions, settings) {
  looked_up <- seedlots_for_accessions(conn, accessions$accession_name)
  seedlots <- accessions |>
    select(accession_name, override = seedlot_name, any_of("number_of_plots")) |>
    left_join(looked_up, by = "accession_name") |>
    mutate(seedlot_name = dplyr::coalesce(override, seedlot_name))

  none  <- seedlots |> filter(is.na(seedlot_name))
  multi <- seedlots |> filter(status == "multiple", is.na(override))
  if (nrow(none) > 0) {
    warning("No seedlot found for: ",
            paste(none$accession_name, collapse = ", "), call. = FALSE)
  }
  if (nrow(multi) > 0) {
    message("Multiple seedlots found (chose most recent) for: ",
            paste(multi$accession_name, collapse = ", "))
  }
  peek(seedlots, "seedlots")
}

# Create the crossing-block study + its plots in T3. Returns a result list with
# the study/plot POST outcomes and the resolved DbIds. Never throws: a failed
# POST is reported and the written CSV remains the GUI-upload fallback.
upload_crossing_block <- function(conn, crossing_block, settings) {
  germ_ids    <- resolve_germplasm_dbids(conn, crossing_block$accession_name)
  location_id <- resolve_location_dbid(conn, settings$location)
  program_id  <- resolve_program_dbid(conn, settings$breeding_program)

  study <- post_study(conn, settings, location_id, program_id)
  result <- list(germ_ids = germ_ids, location_id = location_id,
                 program_id = program_id, study = study, observationunits = NULL,
                 study_dbid = NA_character_)
  if (!study$ok) {
    message("Study POST did not succeed: ", study$error %||% "unknown",
            " — the CSV remains for GUI upload.")
    return(peek(result, "upload_crossing_block"))
  }
  result$study_dbid <- study$response$content$result$studyDbId %||%
    study$response$content$result$data[[1]]$studyDbId
  message("Created study ", settings$trial_name,
          " (studyDbId ", result$study_dbid, ")")
  result$observationunits <- post_observationunits(conn, crossing_block,
                                                   result$study_dbid, germ_ids)
  message(if (result$observationunits$ok) "Created plots (observation units)."
          else paste0("Plot POST did not succeed: ",
                      result$observationunits$error,
                      " — CSV remains for GUI upload."))
  peek(result, "upload_crossing_block")
}

# Orchestrator: run the whole crossing-block script.
#   get_seedlots (default FALSE) : if TRUE, look up each accession's seedlot from
#       T3 via resolve_seedlots() (needs a connection). FALSE (default) uses the
#       seedlot_name column from the input file, with no network.
#   upload (default FALSE) : also POST the crossing block to T3 over BrAPI.
# A connection is opened only if get_seedlots or upload is TRUE.
run_crossing_block <- function(settings, conn = NULL,
                               get_seedlots = FALSE, upload = FALSE) {
  accessions <- read_accession_list(settings)
  if ((get_seedlots || upload) && is.null(conn)) {
    conn <- connect_t3(settings$target)
  }
  if (get_seedlots) {
    seedlots <- resolve_seedlots(conn, accessions, settings)
  } else {
    message("[no seedlot lookup] Using seedlot_name from the input.")
    seedlots <- accessions |>
      select(accession_name, seedlot_name, any_of("number_of_plots"))
  }
  block <- build_crossing_block(accessions |> select(accession_name),
                                seedlots, settings)
  path <- write_crossing_block(block, settings)
  message("Wrote crossing-block file: ", path)

  result <- list(accessions = accessions, seedlots = seedlots,
                 crossing_block = block, path = path, upload = NULL)
  if (upload) result$upload <- upload_crossing_block(conn, block, settings)
  invisible(result)
}

# ==========================================================================
# Crosses (script-2 equivalent)
# ==========================================================================

# Read + validate the cross list. Adds an empty cross_unique_id column if the
# user omitted it (ids are then auto-generated downstream).
read_cross_list <- function(settings) {
  cross_list <- read_input_csv(settings$cross_input)
  req <- c("female_parent", "male_parent", "cross_type", "number_of_seeds")
  missing_cols <- setdiff(req, names(cross_list))
  if (length(missing_cols) > 0) {
    stop("cross list is missing column(s): ",
         paste(missing_cols, collapse = ", "), call. = FALSE)
  }
  if (!"cross_unique_id" %in% names(cross_list)) {
    cross_list$cross_unique_id <- NA_character_
  }
  peek(cross_list, "cross_list")
}

# Read back the crossing-block file written by script 1 (used to map parent
# plot_names -> accession names). Errors if it is missing.
read_crossing_block_file <- function(settings) {
  cb_path <- here::here("output",
                        paste0(settings$trial_name, "_upload.xlsx"))
  if (!file.exists(cb_path)) {
    stop("Crossing-block file not found: ", cb_path,
         "\nRun run_crossing_block() (or its stages) first.", call. = FALSE)
  }
  cb <- readxl::read_excel(cb_path, col_types = "text")
  peek(cb, "crossing_block")
}

# Upload the crossing project, crosses (with seed counts), F1 progenies, and
# (when present) F2 derived accessions. Returns a result list of POST outcomes;
# never throws — each written file is the GUI-upload fallback.
# Assumptions: F1 pedigree = female/male; F2 pedigree = self of the F1 source.
upload_crosses <- function(conn, artifacts, settings) {
  program_id <- resolve_program_dbid(conn, settings$breeding_program)

  cp <- post_crossingproject(conn, settings, program_id)
  if (!cp$ok) {
    message("Crossing-project POST did not succeed: ", cp$error %||% "unknown",
            " — files remain for GUI upload.")
    cp_dbid <- NA_character_
  } else {
    cp_dbid <- cp$response$content$result$crossingProjectDbId %||%
      cp$response$content$result$data[[1]]$crossingProjectDbId
    message("Created crossing project ", settings$log_of_crosses_made_name,
            " (", cp_dbid, ")")
  }

  plot_names <- unique(c(artifacts$new_crosses$female_parent,
                         artifacts$new_crosses$male_parent))
  plot_ids <- resolve_observationunit_dbids(conn, plot_names)
  cr <- post_crosses(conn, artifacts$new_crosses,
                     artifacts$field_crossing_data, cp_dbid, plot_ids)
  message(if (cr$ok) "Created crosses (with seed counts)."
          else paste0("Cross POST did not succeed: ", cr$error,
                      " — files remain for GUI upload."))

  combo <- setNames(artifacts$new_crosses$cross_combination,
                    artifacts$new_crosses$cross_unique_id)
  f1 <- artifacts$progenies |>
    transmute(name = progeny_name, pedigree = unname(combo[cross_unique_id]))
  g1 <- post_germplasm(conn, f1)
  message(if (g1$ok) paste0("Created ", nrow(f1), " F1 progeny accessions.")
          else paste0("F1 germplasm POST did not succeed: ", g1$error,
                      " — files remain for GUI upload."))

  g2 <- NULL
  if (is.null(artifacts$derived)) {
    message("No num_F2_per_seed column — skipping F2 derived accessions.")
  } else {
    f2 <- artifacts$derived |>
      transmute(name = derived_accession_name,
                pedigree = paste0(source_name, "/", source_name))
    g2 <- post_germplasm(conn, f2)
    message(if (g2$ok) paste0("Created ", nrow(f2), " F2 derived accessions.")
            else paste0("F2 germplasm POST did not succeed: ", g2$error,
                        " — files remain for GUI upload."))
  }
  peek(list(crossing_project = cp, crosses = cr, f1 = g1, f2 = g2),
       "upload_crosses")
}

# Orchestrator: run the whole crosses script. Default `upload = FALSE` builds +
# writes the files only; pass `upload = TRUE` to also POST to T3 over BrAPI.
# Returns every intermediate.
run_crosses <- function(settings, conn = NULL, upload = FALSE) {
  cross_list     <- read_cross_list(settings)
  crossing_block <- read_crossing_block_file(settings)
  artifacts      <- build_cross_files(cross_list, crossing_block, settings)
  paths          <- write_cross_files(artifacts, settings)
  walk2(names(paths), paths, ~ message("Wrote ", .x, ": ", .y))

  result <- list(cross_list = cross_list, crossing_block = crossing_block,
                 artifacts = artifacts, paths = paths, upload = NULL)
  if (upload) {
    if (is.null(conn)) conn <- connect_t3(settings$target)
    result$upload <- upload_crosses(conn, artifacts, settings)
  }
  invisible(result)
}
