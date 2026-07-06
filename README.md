# BrAPI_track_crosses

Scripts to record a breeding program's crossing pipeline in the **T3/Oat**
Breedbase over [BrAPI](https://brapi.org/), replacing the manual, GUI-driven
spreadsheet uploads described in
`docs/SOP – Accessions to Plants to Accessions.pdf`.

You drive it **from the RStudio console** as named stage functions. Two
orchestrators cover the whole cycle:

1. **`run_crossing_block(settings)`** — from a list of parent accessions, look up
   their seedlots, build the crossing-block trial file, and upload it.
2. **`run_crosses(settings)`** — from a list of crosses (with seed counts), build
   and upload the crosses, seed counts, F1 progenies, and F2 derived accessions.

…or you call the individual stages one at a time so every intermediate lands in
the Global Environment for inspection (that is the point of **evaluate mode** —
see `EVALUATION.md`).

Every stage **always writes the upload files to `output/`** (a guaranteed
artifact you can upload through the T3 GUI as a fallback), and by default pushes
to the **sandbox** `oat-sandbox.triticeaetoolbox.org`. Production
(`oat.triticeaetoolbox.org`) is only touched when you set `target = "production"`.

See **`DESIGN.md`** for the architecture and **`EVALUATION.md`** for a
step-by-step, function-by-function walkthrough.

## Prerequisites

- R with the packages: `tidyverse`, `here`, `yaml`, `readr`, `writexl`,
  `readxl`, `testthat`, and the `BrAPI` package (which ships the predefined
  `T3/Oat Sandbox` and `T3/Oat` connections).
- A T3/Oat account (the same login for the sandbox and production).

## One-time setup: credentials

Create a `.Renviron` file in the project root (it is gitignored). Use **either**
a username/password **or** a token:

```
T3_USERNAME=your_username
T3_PASSWORD=your_password
# or, instead of the two above:
# T3_TOKEN=your_api_token
```

If neither is set, `connect_t3()` falls back to an **interactive login prompt**.
Restart R after editing `.Renviron` so it is picked up.

## Inputs

Copy the templates and edit them (the real filenames are gitignored-friendly
and are what the scripts read by default):

```
cp data/accession_list_template.csv data/accession_list.csv
cp data/cross_list_template.csv     data/cross_list.csv
```

- **`data/accession_list.csv`** — one row per parent accession, in the order you
  want them planted in the crossing block.
  - `accession_name` (required) — must match the accession name in T3.
  - `seedlot_name` (optional) — leave blank to let the script pick the most
    recent seedlot; fill in to override.
- **`data/cross_list.csv`** — one row per cross.
  - `cross_unique_id` (optional) — leave the whole column blank to auto-generate
    `ARSNY{YY}{W|S}{CCC}` ids; or fill in every row yourself (no mixing).
  - `female_parent`, `male_parent` (required) — the **plot_name** of each parent
    from the crossing-block file produced by `run_crossing_block()` (see
    `output/`).
  - `cross_type` (required) — e.g. `biparental`.
  - `number_of_seeds` (required) — seeds obtained from the cross; one F1 progeny
    is created per seed.
  - `num_F2_per_seed` (optional) — how many F2 derived accessions to mint per
    seed. **Omit this whole column** to skip the F2 derived-accessions step
    entirely (no `F1_to_Accessions.xlsx` file, no F2 upload); crosses and F1
    progenies still run. Leaving it out is fine when F2 counts aren't decided
    yet — add it and re-run later.

Edit **`config/params.yml`** once per crossing cycle: the two experiment names,
`season` (`W`/`S`), `year_code`, year, planting date, description, and the
program/location constants. Every field is documented inline in that file.

## Running (from the RStudio console)

Source the bootstrap once, then run the two orchestrators in order. Start on the
sandbox.

```r
source(here::here("code", "settings.R"))
s <- load_settings("run")                 # or "evaluate" to step through

run_crossing_block(s)                      # seedlot lookup + build + upload
run_crosses(s)                             # crosses, seeds, F1, F2
```

Each orchestrator returns a list of every intermediate, so capture it if you
want to inspect afterwards: `r1 <- run_crossing_block(s)` then
`r1$crossing_block`, `r1$seedlots`, `r1$upload`, etc.

Common variations:

- **Build files without uploading** (dry run / pure-GUI route) — pass
  `upload = FALSE`: `run_crossing_block(s, upload = FALSE)`. No network calls; the
  `output/` files are still written.
- **Target production** — set it when loading settings:
  `s <- load_settings("run", target = "production")` (defaults to `sandbox`).
- **Evaluate vs. run mode** — `load_settings("evaluate")` steps you into each
  stage with the debugger and prints a `peek()` summary after each; `"run"` goes
  straight through, silently. Flip mid-session with `set_mode("run")` /
  `set_mode("evaluate")`. See `EVALUATION.md`.
- **Different input/params paths** — arguments to `load_settings()`:
  `accession_input=`, `cross_input=`, `config=`.

Running the individual stages instead of the orchestrators (recommended while
evaluating) is covered in `EVALUATION.md`.

## Outputs

Written to `output/` (gitignored), named from `config/params.yml`:

| File | Corresponds to (SOP / template tab) |
|---|---|
| `{trial_name}_crossing_block.csv` | Crossing_block_experiment template |
| `{crossing_experiment}_new_crosses.csv` | Upload_new_crosses |
| `{crossing_experiment}_field_crossing_data.xlsx` | Upload_field_crossing_data |
| `{crossing_experiment}_progenies.csv` | Upload_progenies |
| `{crossing_experiment}_F1_to_Accessions.xlsx` | F1_to_F2_accessions (only when `num_F2_per_seed` is present) |

If a BrAPI upload step reports it did not succeed, the corresponding file above
is your fallback: upload it through the matching T3 GUI dialog (see `DESIGN.md`
for the dialog-to-file mapping).

## Testing

Offline unit tests (no network) cover the naming conventions and every file
builder against the template values:

```sh
Rscript tests/testthat.R
```

## Troubleshooting

- **"Input file not found"** — copy the matching `*_template.csv` (the error
  prints the exact `cp` command).
- **"No seedlot found for: …"** — that accession has no seedlot in T3; add a
  `seedlot_name` override in `data/accession_list.csv`, or fix the accession
  name.
- **"Multiple seedlots found (chose most recent)"** — the recency pick is a
  heuristic (`createdDate`, else a year in the seedlot name). If it guessed
  wrong, set `seedlot_name` explicitly.
- **Login prompt keeps appearing** — `.Renviron` isn't being read; confirm it is
  in the project root and restart R.
- **A `... POST did not succeed` message** — Breedbase declined that write over
  BrAPI. The `output/` file is intact; upload it via the T3 GUI dialog.
- **"Crossing-block file not found"** — run `run_crossing_block()` first;
  `run_crosses()` reads that file to map parent plot_names to accession names.
- **A stage keeps dropping into the debugger** — you are in evaluate mode; run
  `set_mode("run")` (or `disarm_evaluation()`).
