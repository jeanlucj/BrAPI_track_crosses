# ---------------------------------------------------------------------------
# seedlot_lookup.R
# Given accession names, find the "most recent" seedlot for each via the T3
# Search Wizard.
#
# We query the wizard ONE ACCESSION AT A TIME, because the wizard returns a flat
# list of matching seedlots with no accession attribution — so a single
# all-accessions call cannot tell us which seedlot belongs to which accession.
# (Fetching /seedlots/{id} does not help: Breedbase's BrAPI SeedLot object does
# not reliably carry a germplasmName to map back from.) Accession names are
# resolved to ids once up front so the per-accession seedlot calls are cheap.
#
# "Most recent" is a heuristic: the largest 4-digit year embedded in the seedlot
# name (Breedbase seedlot names are year-coded; createdDate is often unreliable).
# Accessions with several seedlots are flagged "multiple"; none, "none".
# ---------------------------------------------------------------------------
library(tidyverse)

# Pull a 4-digit year (19xx/20xx) out of a seedlot name, or NA.
.year_from_name <- function(x) {
  m <- stringr::str_extract(x, "(19|20)\\d{2}")
  suppressWarnings(as.integer(m))
}

# Return a tibble: accession_name, seedlot_name, seedLotDbId, recency, status
#   status: "ok" (one seedlot), "multiple" (chose most recent of several),
#           "none" (no seedlot found, or accession name not in the database).
seedlots_for_accessions <- function(conn, accession_names, verbose = TRUE) {
  accession_names <- unique(accession_names)

  # Resolve accession names -> ids once. Passing ids (not names) to the seedlot
  # wizard below skips its internal name lookup (which scans every accession).
  if (verbose) message("Resolving accession ids ...")
  acc_map <- conn$wizard("accessions", verbose = verbose)$data$map

  none_row <- function(nm) {
    tibble(accession_name = nm, seedlot_name = NA_character_,
           seedLotDbId = NA_character_, recency = NA_real_, status = "none")
  }

  purrr::map_dfr(accession_names, function(nm) {
    id <- acc_map[[nm]]
    if (is.null(id)) return(none_row(nm))

    w <- conn$wizard("seedlots", list(accessions = id), verbose = verbose)
    sl_names <- w$data$names
    sl_ids   <- w$data$ids
    if (length(sl_names) == 0) return(none_row(nm))

    rec <- as.numeric(.year_from_name(sl_names))
    ord <- order(rec, sl_names, decreasing = TRUE, na.last = TRUE)
    tibble(
      accession_name = nm,
      seedlot_name   = sl_names[[ord[1]]],
      seedLotDbId    = as.character(sl_ids[[ord[1]]]),
      recency        = rec[ord[1]],
      status         = if (length(sl_names) > 1) "multiple" else "ok"
    )
  })
}
