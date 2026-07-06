# ---------------------------------------------------------------------------
# t3_connect.R
# Open an authenticated BrAPI connection to T3/Oat. Defaults to the sandbox;
# production requires an explicit target = "production".
#
# Auth resolution order:
#   1. T3_TOKEN                       (env / .Renviron) -> used directly
#   2. T3_USERNAME + T3_PASSWORD      (env / .Renviron) -> $login()
#   3. interactive $login() prompt    (asks for username/password)
# ---------------------------------------------------------------------------
library(tidyverse)

# Map our two target keywords to the installed BrAPI connection names.
.t3_connection_name <- function(target = c("sandbox", "production")) {
  target <- match.arg(target)
  switch(target,
         sandbox    = "T3/Oat Sandbox",
         production = "T3/Oat")
}

# Return an authenticated BrAPIConnection.
connect_t3 <- function(target = c("sandbox", "production"), verbose = TRUE) {
  target <- match.arg(target)
  conn_name <- .t3_connection_name(target)
  conn <- BrAPI::getBrAPIConnection(conn_name)
  if (verbose) message("Connecting to ", conn_name, " (", conn$host, ")")

  token <- Sys.getenv("T3_TOKEN", unset = "")
  user  <- Sys.getenv("T3_USERNAME", unset = "")
  pass  <- Sys.getenv("T3_PASSWORD", unset = "")

  if (nzchar(token)) {
    conn$login(token = token)
    if (verbose) message("Authenticated with T3_TOKEN from environment.")
  } else if (nzchar(user) && nzchar(pass)) {
    conn$login(username = user, password = pass)
    if (verbose) message("Authenticated as ", user, " (from environment).")
  } else {
    if (verbose) message("No T3_TOKEN / T3_USERNAME+T3_PASSWORD found; ",
                         "prompting for login.")
    conn$login()  # interactive readline + askpass
  }
  conn
}
