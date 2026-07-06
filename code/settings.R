# ---------------------------------------------------------------------------
# settings.R
# The single entry point. Source this once at the top of an RStudio session:
#
#     source(here::here("code", "settings.R"))
#     s <- load_settings("evaluate")     # or "run"
#
# It loads packages, sources the whole code library + stages, and gives you
# load_settings()/set_mode() plus the evaluate-mode debugging controls.
#
# Two modes:
#   • "evaluate" (default): every stage function is armed with debug(), so each
#     call drops into the RStudio debugger; peek() prints step summaries. Best
#     for stepping through and assessing the code. Stays armed until you switch
#     to run mode (debug() is used rather than debugonce() because debugonce
#     cannot be reliably cancelled — see disarm_evaluation()).
#   • "run": no debugger, peek() is silent. For when you trust it and just want
#     results.
#
# For a one-shot step into a single function, call debugonce(fn) yourself.
# ---------------------------------------------------------------------------
library(tidyverse)
suppressMessages(library(BrAPI))
here::i_am("code/settings.R")

# --- load the library + stages --------------------------------------------
local({
  files <- c("nomenclature.R", "build_crossing_block.R", "build_cross_files.R",
             "seedlot_lookup.R", "t3_connect.R", "brapi_upload.R",
             "inspect.R", "stages.R")
  for (f in files) source(here::here("code", f))
})

# Stage/builder functions worth stepping through in evaluate mode. The run_*
# orchestrators are deliberately excluded so calling them does not double-break;
# the inner stages they call are armed instead. To step into a lower-level
# helper (e.g. make_plot_name), debugonce() it yourself before the call.
STAGE_FUNCTIONS <- c(
  "read_accession_list", "resolve_seedlots", "build_crossing_block",
  "write_crossing_block", "upload_crossing_block",
  "read_cross_list", "read_crossing_block_file", "build_cross_files",
  "write_cross_files", "upload_crosses"
)

# Arm debug() on every stage function: each call drops into the debugger until
# disarmed. (debug(), not debugonce(): debugonce cannot be cancelled, so run
# mode could not reliably turn stepping back off.)
arm_evaluation <- function() {
  for (fn in STAGE_FUNCTIONS) {
    if (exists(fn, mode = "function") && !isdebugged(get(fn))) debug(get(fn))
  }
  message("Evaluate mode: armed debug() on ", length(STAGE_FUNCTIONS),
          " stage functions — each breaks into the debugger until ",
          "set_mode('run'). Type 'c' to finish a stage, 's' to step into a call.")
  invisible(STAGE_FUNCTIONS)
}

# Turn stepping back off for every stage function.
disarm_evaluation <- function() {
  for (fn in STAGE_FUNCTIONS) {
    if (exists(fn, mode = "function") && isdebugged(get(fn))) undebug(get(fn))
  }
  invisible(STAGE_FUNCTIONS)
}

# Switch modes mid-session without re-sourcing: toggles the inspect option and
# arms/disarms the debugger.
set_mode <- function(mode = c("evaluate", "run")) {
  mode <- match.arg(mode)
  options(track_crosses.inspect = (mode == "evaluate"))
  if (mode == "evaluate") arm_evaluation() else disarm_evaluation()
  message("Mode set to '", mode, "'.")
  invisible(mode)
}

# Build the `settings` list: everything from config/params.yml plus the runtime
# fields the stages need. `inspect` defaults from the mode but can be forced.
load_settings <- function(mode = c("evaluate", "run"),
                          target = "sandbox",
                          inspect = NULL,
                          config = "config/params.yml",
                          accession_input = "data/accession_list.csv",
                          cross_input = "data/cross_list.csv") {
  mode <- match.arg(mode)
  if (!target %in% c("sandbox", "production")) {
    stop("target must be 'sandbox' or 'production', got: ", target,
         call. = FALSE)
  }
  if (is.null(inspect)) inspect <- (mode == "evaluate")

  params <- yaml::read_yaml(here::here(config))
  settings <- c(params, list(mode = mode, target = target, inspect = inspect,
                             accession_input = accession_input,
                             cross_input = cross_input))

  options(track_crosses.inspect = inspect)
  if (mode == "evaluate") arm_evaluation()
  message("Loaded settings: mode='", mode, "', target='", target,
          "', inspect=", inspect, ".")
  settings
}
