# EVALUATION — stepping through the pipeline

This is the hands-on runbook for assessing the code from the **RStudio console**,
one stage at a time. Each stage is a function that returns a plain object, so you
assign it to a variable, look at it (Environment pane, `View()`, or just type its
name), and only then move on. In evaluate mode each stage also drops into the
debugger so you can watch it run line by line.

Nothing here touches the network unless you call `connect_t3()` / an
`upload_*` / `run_*(upload = TRUE)` step, so you can evaluate the whole build
offline first.

## 0. Bootstrap

```r
source(here::here("code", "settings.R"))
s <- load_settings("evaluate")     # inspect on; stages armed with debug()
```

`s` is a plain list: everything from `config/params.yml` (e.g. `s$trial_name`,
`s$season`, `s$breeding_program`) plus `s$mode`, `s$target` (`"sandbox"`),
`s$inspect`, and the input paths. Read it to see every assumption the run will
carry.

**Controls while evaluating**

- In the debugger: `n` next line, `s` step into a call, `c` finish this stage,
  `Q` quit. The RStudio editor highlights the current line and the Environment
  pane shows the function's local variables changing.
- `peek(x)` prints a compact summary of any object any time (dims, columns, first
  rows, seedlot status counts). Stages call it on their result automatically in
  evaluate mode.
- To step into a lower-level helper too, e.g. `debugonce(make_plot_name)` right
  before the stage that calls it.
- Done evaluating? `set_mode("run")` turns off the debugger and silences `peek`.
  `set_mode("evaluate")` turns it back on.

## 1. Crossing block, stage by stage

```r
accessions <- read_accession_list(s)
```
Returns a tibble, one row per parent accession + seedlot, with `accession_name`,
`seedlot_name` (added as `NA` if you didn't supply it), and `number_of_plots`
(added as `"1"` if absent).
*Assumption:* row order here becomes plot order in the block.

By default (`get_seedlots = FALSE`) the seedlots come straight from your input,
with no network:

```r
seedlots <- accessions |> dplyr::select(accession_name, seedlot_name, number_of_plots)
```

To have T3 pick each accession's seedlot for you instead (`get_seedlots = TRUE`),
look them up over the wizard:

```r
conn <- connect_t3(s$target)                 # login; sandbox
seedlots <- resolve_seedlots(conn, accessions, s)
```
That returns a tibble keyed by `accession_name` with the chosen `seedlot_name`,
`seedLotDbId`, and a `status` column (`ok` / `multiple` / `none`).
*Assumptions:* one seedlot per accession, chosen by the year embedded in the
seedlot name; a `seedlot_name` you typed in the input always overrides the
lookup. Watch for a warning listing accessions with **no** seedlot.

```r
block <- build_crossing_block(dplyr::select(accessions, accession_name), seedlots, s)
```
Returns the 15-column crossing-block tibble (`CROSSING_BLOCK_COLS`). Check
`block$plot_name` — it should read
`{trial_name}_{accession w/o spaces}_PLOT_{n}` — and that `trial_type` is
`crossing_block_trial`. This is exactly the "Upload Existing Trial" spreadsheet.
*Assumptions:* **one plot per seedlot**, replicated by `number_of_plots` — an
accession listed with several seedlots (several rows) gets one plot per seedlot,
and each row's `number_of_plots` (default 1) multiplies that. Every plot gets a
distinct plot_number/plot_name; plots are numbered after the seedlot join.

```r
path <- write_crossing_block(block, s)       # -> output/{trial_name}_upload.xlsx
```

That is the whole default flow: build and write the file, then upload it by hand
(README > "Uploading to T3"). To POST it over BrAPI instead:

```r
conn <- connect_t3(s$target)                          # login; sandbox
study_res <- upload_crossing_block(conn, block, s)    # experimental
```
`upload_crossing_block()` returns a list: the resolved DbIds, and the `study` and
`observationunits` POST results (each `list(ok, error, response)`). If `ok` is
`FALSE`, the written `_upload.xlsx` is your GUI fallback.

Or do all of the above at once: `r1 <- run_crossing_block(s)` builds the file
from your input (add `get_seedlots = TRUE` to look seedlots up from T3, or
`upload = TRUE` to also POST). `r1` holds `accessions`, `seedlots`,
`crossing_block`, `path`, `upload`.

## 2. Crosses, stage by stage

```r
cross_list     <- read_cross_list(s)
crossing_block <- read_crossing_block_file(s)   # reads the .xlsx from stage 1
artifacts      <- build_cross_files(cross_list, crossing_block, s)
```
`artifacts` is a list of tibbles: `new_crosses`, `field_crossing_data`,
`progenies`, and `derived` (or `NULL` when `num_F2_per_seed` is absent). Things to
verify against the SOP / template tabs:
- `new_crosses$cross_unique_id` — `ARSNY{YY}{W|S}{CCC}` (auto-generated when the
  input column is blank).
- `new_crosses$cross_combination` — `femaleAccession/maleAccession`, resolved from
  the parent **plot_names** via `crossing_block` (not by reversing the
  space-stripped plot name).
- `progenies` — one row per seed, `progeny_name = cross_id + {SS}`.
- `derived` — `num_F2_per_seed` rows per progeny, `+ {AAA}`.

```r
paths <- write_cross_files(artifacts, s)     # 3 or 4 files in output/
```
Writes `new_crosses` (`.csv`), plus `field_crossing_data`, `progenies`, and
`derived` (`.xlsx`, since their T3 upload dialogs require xls/xlsx). Then upload
by hand (README > "Uploading to T3"). To POST over BrAPI instead:

```r
conn <- connect_t3(s$target)                       # login; sandbox
upload_res <- upload_crosses(conn, artifacts, s)   # experimental
```
`upload_crosses()` returns `list(crossing_project, crosses, f1, f2)` of POST
results (`f2` is `NULL` when there's no derived artifact).
*Assumptions:* F1 pedigree = `female/male`; F2 pedigree = self of the F1 source
(`source/source`). These are the least-certain BrAPI mappings — verify them on the
sandbox.

Or all at once: `r2 <- run_crosses(s)` builds the files only; add `upload = TRUE`
to also POST.

## 3. What to confirm on the sandbox

After an `upload = TRUE` run against `oat-sandbox.triticeaetoolbox.org`, confirm
the records landed — e.g. `conn$search("/germplasm", body = list(germplasmNames = artifacts$progenies$progeny_name))`
or browse the sandbox UI — and note anything that reported "POST did not succeed"
so you can fall back to the matching GUI dialog (see the table in `DESIGN.md`).
Only then promote with `s <- load_settings("run", target = "production")`.

## 4. The offline test suite

```r
# from a shell, or testthat::test_dir(here::here("tests","testthat")) in R
Rscript tests/testthat.R
```
Covers the naming conventions, every file builder against the template values,
and the run/evaluate mode behavior — all without a network.
