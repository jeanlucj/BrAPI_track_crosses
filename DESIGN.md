# DESIGN — BrAPI_track_crosses

This document maps the system for someone evaluating or extending it: what each
file does, how the pieces fit, and a numbered walkthrough to step through the
whole pipeline and check it against the SOP.

## The pipeline

The program's crossing cycle (from
`docs/SOP – Accessions to Plants to Accessions.pdf`) is five T3 uploads. The
code produces and uploads them in two runs:

```
data/accession_list.csv ─┐
config/params.yml ───────┤  run_crossing_block(settings)
                         └▶ seedlot lookup ─▶ crossing-block file ─▶ POST study + plots
                                                     │
                                                     ▼ (plot_name ↔ accession map)
data/cross_list.csv ─────┐
config/params.yml ───────┤  run_crosses(settings)
                         └▶ new crosses ─▶ POST crossing project + crosses
                            seed counts
                            F1 progenies  ─▶ POST germplasm (pedigree = female/male)
                            F2 derived*   ─▶ POST germplasm (pedigree = self of F1)

* F2 derived accessions are only built/uploaded when the cross list carries a
  `num_F2_per_seed` column; omit the column to skip that stage.
```

Each orchestrator is just a sequence of **named stage functions** you can also
call one at a time from the console (that is what evaluate mode is for).

## Three layers

1. **Library** (`nomenclature.R`, `build_crossing_block.R`, `build_cross_files.R`,
   `seedlot_lookup.R`, `t3_connect.R`, `brapi_upload.R`) — pure builders + BrAPI
   wrappers. Unit-tested offline; the builders return tibbles and always write
   files. The BrAPI layer is best-effort on top; if a POST fails the files remain
   as the GUI-upload fallback.
2. **Stages** (`stages.R`) — one named function per pipeline step, each returning
   a plain object so intermediates land in the Global Environment. Thin glue over
   the library (column checks, seedlot override + warnings, DbId resolution + POST
   sequencing) plus the two `run_*` orchestrators.
3. **Bootstrap** (`settings.R`) — the single `source()` entry point. Loads
   packages, sources the library + stages, reads `params.yml` into `settings`,
   and provides the run/evaluate mode controls.

Design principle: **pure builders are separated from network I/O**, and
**orchestration is separated from the entry point**, so any stage can be run and
inspected on its own.

## Run vs. evaluate mode

`load_settings(mode)` returns the `settings` list and sets the mode:

- **evaluate** — `arm_evaluation()` calls `debug()` on every function in
  `STAGE_FUNCTIONS`, so each drops into the RStudio debugger on every call, and
  `options(track_crosses.inspect = TRUE)` makes `peek()` print a summary after
  each stage. Stays on until you switch.
- **run** — no debugger, `peek()` silent.

`debug()` is used rather than `debugonce()` because `debugonce()` cannot be
cancelled (`undebug()`/`isdebugged()` don't see it), which would make
`set_mode("run")` unable to reliably turn stepping back off. For a one-shot step
into a single (possibly lower-level) function, call `debugonce(fn)` yourself.
`peek()` (in `inspect.R`) returns its input invisibly, so it never disturbs the
value being assigned.

## Files and what each one owns

| File | Location | Responsibility |
|---|---|---|
| `nomenclature.R` | `code/` | Pure name builders — the one place the `ARSNY…` conventions live (`make_cross_id`, `make_progeny_name`, `make_derived_name`, `make_plot_name`, `zero_pad`). |
| `build_crossing_block.R` | `code/` | Pure: accession list + seedlot map + params → crossing-block tibble (`CROSSING_BLOCK_COLS`); `write_crossing_block()`. One plot **per seedlot**, each replicated by the row's `number_of_plots` (default 1); every plot gets a distinct plot_name. |
| `build_cross_files.R` | `code/` | Pure: cross list + crossing-block map → the downstream tibbles; parent `plot_name`→accession resolution; `write_cross_files()`. The F2 `derived` tibble/file is produced only when the cross list has a `num_F2_per_seed` column. |
| `seedlot_lookup.R` | `code/` | `seedlots_for_accessions()` — Search Wizard + `/seedlots` records + "most recent" heuristic; flags none/multiple. |
| `t3_connect.R` | `code/` | `connect_t3()` — picks the `T3/Oat Sandbox` or `T3/Oat` BrAPI connection and authenticates (`.Renviron` token / user+pass, else interactive). |
| `brapi_upload.R` | `code/` | DbId resolvers and `post_*()` wrappers; each returns `list(ok, error, response)` and never throws. |
| `settings.R` | `code/` | Bootstrap: sources everything, `load_settings()`, `set_mode()`, `arm_evaluation()`/`disarm_evaluation()`, `STAGE_FUNCTIONS`. The one file you `source()`. |
| `stages.R` | `code/` | Named stage functions (`read_accession_list`, `resolve_seedlots`, `upload_crossing_block`, `read_cross_list`, `read_crossing_block_file`, `upload_crosses`) + the `run_crossing_block()` / `run_crosses()` orchestrators + `read_input_csv()`. |
| `inspect.R` | `code/` | `peek()` — optional compact step summary; no-op when inspection is off. |
| `params.yml` | `config/` | Per-cycle metadata and constants. |
| `accession_list_template.csv`, `cross_list_template.csv` | `data/` | Input templates. |
| `test-nomenclature.R`, `test-build.R`, `test-settings.R` | `tests/testthat/` | Offline tests of names, builders, and mode behavior. |

## How the artifacts map to BrAPI and to the GUI fallback

| Artifact (file in `output/`) | BrAPI write | GUI fallback dialog |
|---|---|---|
| Crossing block | `POST /studies` + `POST /observationunits` | Manage > Field Trials > Upload Existing Trial |
| New crosses | `POST /crossingprojects` + `POST /crosses` | Crossing experiment detail > add crosses |
| Field crossing data (seed counts) | seed count in `POST /crosses` additionalInfo | Upload field crossing data (xls/xlsx) |
| F1 progenies | `POST /germplasm` (pedigree = female/male) | Progenies and Family Names > Upload progeny names |
| F2 derived accessions (`_F1_to_Accessions.xlsx`, only when `num_F2_per_seed` present) | `POST /germplasm` (pedigree = self of F1) | Manage > Accessions > Add Derived Accessions |

The Oat sandbox's `/serverinfo` advertises POST for all of these; still, run the
sandbox first — Breedbase's BrAPI write semantics can differ from its GUI
uploads, and the derived-accession pedigree/seed-count mappings are the least
certain. Whatever a POST declines, upload the file via the dialog above.

## Naming conventions (single source: `code/nomenclature.R`)

- Cross id: `ARSNY{YY}{W|S}{CCC}` — e.g. `ARSNY27W087`.
- F1 progeny / seed-within-cross: `+ {SS}` — e.g. `ARSNY27W08703`.
- F2 derived accession: `+ {AAA}` — e.g. `ARSNY27W08703044`.
- Plot name: `{trial_name}_{accession, spaces removed}_PLOT_{n}`.

## Stepping through it to evaluate

The hands-on, function-by-function walkthrough — exact console lines, the object
each stage returns and its expected shape, and the assumptions each stage makes —
lives in **`EVALUATION.md`**. In short:

1. **Read the conventions** in `code/nomenclature.R`, then `Rscript tests/testthat.R`
   (offline) checks the `ARSNY27W087 / …08703 / …08703044` chain and every builder
   against the template tabs.
2. **Dry-run without a network** in `evaluate` mode and call the stages one at a
   time (or `run_crossing_block(s, upload = FALSE)` / `run_crosses(s, upload = FALSE)`),
   comparing `output/*` to the tabs of the two `data/*.xlsx` templates.
3. **Sandbox integration** (needs a `.Renviron` login): `connect_t3("sandbox")`,
   then upload and verify with `conn$get`/`conn$search`. Note any step that
   reported "POST did not succeed" — those fall back to the GUI dialogs above.
4. **Promote to production** only after the sandbox is clean, via
   `load_settings(..., target = "production")`.
