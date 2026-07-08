# ---------------------------------------------------------------------------
# brapi_upload.R
# DbId resolvers and thin POST wrappers for the write path. Every wrapper
# returns a structured result list(ok = TRUE/FALSE, ids/data, error, response)
# and never stops the pipeline: the generated files are the guaranteed
# fallback for the T3 GUI upload dialogs if a POST is unsupported or misbehaves.
#
# NOTE: T3/Breedbase advertises POST for all endpoints used here (verified via
# /serverinfo on the Oat sandbox), but its BrAPI write semantics can differ
# from the GUI spreadsheet uploads. Run against the sandbox first and verify
# with the GET calls in code/02_* / README before touching production.
# ---------------------------------------------------------------------------
library(tidyverse)

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

# Wrap a POST so a failure is captured rather than thrown.
.safe_post <- function(conn, call, body) {
  out <- tryCatch(
    conn$post(call, body = body, encode = "json"),
    error = function(e) structure(list(error = conditionMessage(e)),
                                  class = "brapi_error")
  )
  if (inherits(out, "brapi_error")) {
    return(list(ok = FALSE, error = out$error, response = NULL))
  }
  status <- out$content$metadata$status %||% list()
  msgs <- purrr::map_chr(status, ~ .x$message %||% "")
  is_err <- any(grepl("error", purrr::map_chr(status, ~ .x$messageType %||% ""),
                      ignore.case = TRUE))
  list(ok = !is_err, error = if (is_err) paste(msgs, collapse = "; ") else NULL,
       response = out)
}

# --- Resolvers ------------------------------------------------------------

# accession names -> named vector accession_name -> germplasmDbId
resolve_germplasm_dbids <- function(conn, names) {
  r <- conn$search("/germplasm", body = list(germplasmNames = as.list(names)))
  recs <- r$combined_data %||% r$content$result$data
  setNames(purrr::map_chr(recs, ~ as.character(.x$germplasmDbId)),
           purrr::map_chr(recs, ~ .x$germplasmName))
}

# location abbreviation/name -> locationDbId (first match)
resolve_location_dbid <- function(conn, location) {
  r <- conn$get("/locations", page = "all", pageSize = 1000)
  recs <- r$combined_data %||% r$content$result$data
  for (.x in recs) {
    if (isTRUE(.x$locationName == location) ||
        isTRUE(.x$abbreviation == location) ||
        isTRUE(.x$additionalInfo$abbreviation == location)) {
      return(as.character(.x$locationDbId))
    }
  }
  NA_character_
}

# plot names -> named vector plot_name -> observationUnitDbId
resolve_observationunit_dbids <- function(conn, plot_names) {
  r <- conn$search("/observationunits",
                   body = list(observationUnitNames = as.list(plot_names)))
  recs <- r$combined_data %||% r$content$result$data
  setNames(purrr::map_chr(recs, ~ as.character(.x$observationUnitDbId)),
           purrr::map_chr(recs, ~ .x$observationUnitName))
}

# program name -> programDbId
resolve_program_dbid <- function(conn, program) {
  r <- conn$get("/programs", query = list(programName = program))
  recs <- r$combined_data %||% r$content$result$data
  if (length(recs) == 0) return(NA_character_)
  as.character(recs[[1]]$programDbId)
}

# --- Write wrappers -------------------------------------------------------

# Create the crossing-block study (trial_type crossing_block_trial).
# Returns the wrapper result; on success, studyDbId is in $response.
post_study <- function(conn, params, location_dbid, program_dbid) {
  body <- list(list(
    studyName        = params$trial_name,
    studyType        = params$trial_type,
    locationDbId     = location_dbid,
    active           = TRUE,
    seasons          = list(as.character(params$year)),
    additionalInfo   = list(
      programDbId      = program_dbid,
      design_type      = params$design_type,
      trial_stock_type = params$trial_stock_type,
      description      = params$description
    )
  ))
  .safe_post(conn, "/studies", body)
}

# Create plots (observation units) for the crossing block.
#   crossing_block : the tibble from build_crossing_block()
#   germ_ids       : named vector accession_name -> germplasmDbId
post_observationunits <- function(conn, crossing_block, study_dbid, germ_ids) {
  units <- purrr::pmap(crossing_block, function(...) {
    row <- list(...)
    list(
      studyDbId           = study_dbid,
      germplasmDbId       = unname(germ_ids[row$accession_name]),
      observationUnitName = row$plot_name,
      observationUnitPosition = list(
        observationLevel = list(levelName = "plot",
                                 levelCode = as.character(row$plot_number)),
        positionCoordinateX = row$plot_number,
        positionCoordinateY = row$block_number
      ),
      additionalInfo = list(seedlot_name = row$seedlot_name %||% NA,
                            num_seed_per_plot = row$num_seed_per_plot)
    )
  })
  .safe_post(conn, "/observationunits", units)
}

# Create the crossing project (the log of crosses).
post_crossingproject <- function(conn, params, program_dbid) {
  body <- list(list(
    crossingProjectName        = params$log_of_crosses_made_name,
    crossingProjectDescription = params$description,
    programDbId                = program_dbid,
    commonCropName             = "Oat"
  ))
  .safe_post(conn, "/crossingprojects", body)
}

# Create crosses. `new_crosses` from build_new_crosses(); `field` from
# build_field_crossing_data(); parents given as plot names, resolved to the
# observationUnitDbId map `plot_ids` (plot_name -> observationUnitDbId).
post_crosses <- function(conn, new_crosses, field, crossing_project_dbid,
                         plot_ids) {
  seeds <- setNames(field$number_of_seeds, field$cross_unique_id)
  body <- purrr::pmap(new_crosses, function(...) {
    row <- list(...)
    list(
      crossName             = row$cross_unique_id,
      crossType             = toupper(row$cross_type),
      crossingProjectDbId   = crossing_project_dbid,
      parent1 = list(parentType = "FEMALE",
                     observationUnitDbId = unname(plot_ids[row$female_parent])),
      parent2 = list(parentType = "MALE",
                     observationUnitDbId = unname(plot_ids[row$male_parent])),
      additionalInfo = list(number_of_seeds = unname(seeds[row$cross_unique_id]))
    )
  })
  .safe_post(conn, "/crosses", body)
}

# Create germplasm from a data frame with columns `name` and `pedigree`
# (pedigree is a "female/male"-style string or NA). Used for both the F1
# progenies and the F2 derived accessions.
post_germplasm <- function(conn, df) {
  body <- purrr::pmap(df, function(name, pedigree, ...) {
    entry <- list(germplasmName = name, defaultDisplayName = name,
                  commonCropName = "Oat")
    if (!is.na(pedigree)) entry$pedigree <- pedigree
    entry
  })
  .safe_post(conn, "/germplasm", body)
}
