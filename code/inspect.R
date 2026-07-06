# ---------------------------------------------------------------------------
# inspect.R
# peek(): an optional, compact "what does this object look like now" printer for
# evaluating the pipeline interactively. Controlled by the option
# `track_crosses.inspect` (set from settings via load_settings()).
#
# It always returns its input invisibly, so it composes in a pipe and never
# changes the value being assigned:
#     seedlots <- resolve_seedlots(conn, accessions, s) |> peek("seedlots")
# When inspection is off it is a silent pass-through.
# ---------------------------------------------------------------------------
library(tidyverse)

# Print a short summary of `x` (when inspection is enabled) and return it
# invisibly. `label` names the object in the printout; if omitted it is guessed
# from the calling expression.
peek <- function(x, label = NULL) {
  if (!isTRUE(getOption("track_crosses.inspect", FALSE))) return(invisible(x))

  if (is.null(label)) label <- deparse(substitute(x))[1]
  cat("\n── peek: ", label, " ", strrep("─", max(0, 40 - nchar(label))),
      "\n", sep = "")

  if (is.data.frame(x)) {
    cat(sprintf("%d row%s x %d cols: %s\n",
                nrow(x), if (nrow(x) == 1) "" else "s", ncol(x),
                paste(names(x), collapse = ", ")))
    if ("status" %in% names(x)) {
      cat("status: ",
          paste(names(table(x$status)), table(x$status), sep = "=",
                collapse = "  "), "\n", sep = "")
    }
    print(utils::head(x, 6))
  } else if (is.list(x)) {
    cat("list with elements: ", paste(names(x), collapse = ", "), "\n", sep = "")
    for (nm in names(x)) {
      el <- x[[nm]]
      shape <- if (is.data.frame(el)) sprintf("%dx%d tibble", nrow(el), ncol(el))
               else if (is.list(el)) sprintf("list[%d]", length(el))
               else sprintf("%s[%d]", class(el)[1], length(el))
      cat("  $", nm, ": ", shape, "\n", sep = "")
    }
  } else {
    cat(class(x)[1], " of length ", length(x), "\n", sep = "")
    print(utils::head(x))
  }
  invisible(x)
}
