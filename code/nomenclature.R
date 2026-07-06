# ---------------------------------------------------------------------------
# nomenclature.R
# Single source of truth for the program's naming conventions.
# All functions are pure (no I/O, no network) so they can be unit-tested.
#
# Convention (from docs/SOP – Accessions to Plants to Accessions.pdf):
#   cross id            ARSNY{YY}{W|S}{CCC}          e.g. ARSNY27W087
#   progeny (F1) / seed ARSNY{YY}{W|S}{CCC}{SS}      e.g. ARSNY27W08703
#   derived (F2)        ARSNY{YY}{W|S}{CCC}{SS}{AAA} e.g. ARSNY27W08703044
# where CCC is a 3-digit cross number, SS a 2-digit seed-within-cross number,
# and AAA a 3-digit accession number, all zero-padded.
# ---------------------------------------------------------------------------
library(tidyverse)

# Zero-pad an integer-like value to `width` characters.
zero_pad <- function(x, width) {
  stringr::str_pad(as.character(as.integer(x)), width = width, pad = "0")
}

# Build a cross id: ARSNY{year_code}{season}{CCC}.
#   year_code : two-character string, e.g. "27"
#   season    : "W" (winter) or "S" (spring)
#   cross_num : integer cross number (1-999)
make_cross_id <- function(year_code, season, cross_num) {
  season <- toupper(season)
  stopifnot(all(season %in% c("W", "S")))
  paste0("ARSNY", year_code, season, zero_pad(cross_num, 3))
}

# Build an F1 progeny / seed-within-cross name: {cross_id}{SS}.
make_progeny_name <- function(cross_id, seed_num) {
  paste0(cross_id, zero_pad(seed_num, 2))
}

# Build an F2 derived accession name: {source_name}{AAA}.
# source_name is a progeny (F1) name, i.e. ARSNY{YY}{W|S}{CCC}{SS}.
make_derived_name <- function(source_name, accession_num) {
  paste0(source_name, zero_pad(accession_num, 3))
}

# Build a T3 plot name. Mirrors the CONCATENATE() in the XL template:
#   {trial_name}_{accession_with_spaces_removed}_PLOT_{plot_number}
make_plot_name <- function(trial_name, accession_name, plot_number) {
  paste0(trial_name, "_", str_remove_all(accession_name, " "),
         "_PLOT_", plot_number)
}
