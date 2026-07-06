# ---------------------------------------------------------------------------
# seedlot_lookup.R
# Given accession names, find the "most recent" seedlot for each via the T3
# Search Wizard, then the full /seedlots records.
#
# "Most recent" is a heuristic (see docs/BrAPIWorkingWithSeedlots.docx):
# prefer createdDate when populated, otherwise a 4-digit year embedded in the
# seedlot name. Ambiguous / missing matches are flagged, not silently dropped.
# ---------------------------------------------------------------------------
library(tidyverse)

# Pull a 4-digit year (19xx/20xx) out of a seedlot name, or NA.
.year_from_name <- function(x) {
  m <- stringr::str_extract(x, "(19|20)\\d{2}")
  suppressWarnings(as.integer(m))
}

# Return a tibble: accession_name, seedlot_name, seedLotDbId, recency, status
#   status: "ok" (one chosen), "multiple" (chose most recent of several),
#           "none" (no seedlot found).
seedlots_for_accessions <- function(conn, accession_names, verbose = TRUE) {
  accession_names <- unique(accession_names)

  wiz <- conn$wizard("seedlots", list(accessions = accession_names),
                     verbose = verbose)
  ids <- wiz$data$ids
  if (length(ids) == 0) {
    return(tibble(accession_name = accession_names, seedlot_name = NA_character_,
                  seedLotDbId = NA_character_, recency = NA, status = "none"))
  }

  resp <- conn$get("/seedlots",
                   query = list(seedLotDbId = ids),
                   page = "all", pageSize = 1000)
  records <- resp$combined_data

  cand <- purrr::map_dfr(records, function(.x) {
    tibble(
      accession_name = .x$germplasmName %||% NA_character_,
      seedlot_name   = .x$seedLotName %||% NA_character_,
      seedLotDbId    = as.character(.x$seedLotDbId %||% NA),
      createdDate    = .x$createdDate %||% NA_character_
    )
  }) |>
    mutate(recency = dplyr::coalesce(
      suppressWarnings(lubridate::as_datetime(createdDate)) |> as.numeric(),
      as.numeric(.year_from_name(seedlot_name))
    ))

  chosen <- cand |>
    filter(!is.na(accession_name)) |>
    group_by(accession_name) |>
    arrange(desc(recency), desc(seedlot_name), .by_group = TRUE) |>
    summarise(seedlot_name = first(seedlot_name),
              seedLotDbId  = first(seedLotDbId),
              recency      = first(recency),
              n            = dplyr::n(),
              .groups = "drop") |>
    mutate(status = if_else(n > 1, "multiple", "ok")) |>
    select(-n)

  # Add rows for any requested accession with no seedlot at all.
  found <- accession_names %in% chosen$accession_name
  result <- bind_rows(
    chosen,
    tibble(accession_name = accession_names[!found],
           seedlot_name = NA_character_, seedLotDbId = NA_character_,
           recency = NA, status = "none")
  )

  # Preserve the caller's accession order.
  result[match(accession_names, result$accession_name), ]
}
