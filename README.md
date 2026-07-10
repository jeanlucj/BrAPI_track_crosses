# BrAPI_track_crosses

Scripts to record Jannink Lab's crossing pipeline in **T3/Oat** (it can also be used on other Breedbase instances). At the moment (9 July 2026) it is helpful to facilitate GUI-driven uploads. The ambition is to enable more of the process to happen with [BrAPI](https://brapi.org/), replacing the GUI-driven spreadsheet uploads described in `docs/SOP – Accessions to Plants to Accessions.pdf`.

Edit a [yaml configuration file](config/params.yml) and run scripts **from the RStudio console**. Two scripts:

1.  **`run_crossing_block(settings)`** — uses `data/accession_list.csv` (see below) to build the trial upload file for the crossing-block trial.\

2.  **`run_crosses(settings)`** — once you have made some crosses and have a log of them in `data/cross_list.csv` use that to build upload files for the crosses, their seed counts, the F1 progenies from them, and to create F2 derived-accessions from each F1 progeny.

    Note that because we will often be working with heterogeneous **and** heterozygous **parents**, each F1 seed will be unique hence effort to track F1 seeds individually.

To see how the scripts work and ensure it's doing what you want, you can call the individual stages one at a time so every intermediate goes to the Global Environment for inspection (that is the point of **evaluate mode** — see `EVALUATION.md`).

By default these scripts only build the upload files in `output/`. **They do not attempt BrAPI pushes to T3.** You upload the files through the T3 GUI — the step-by-step instructions are in [Uploading to T3](#uploading-to-t3-manual-via-the-gui). Direct BrAPI upload is available but opt-in (`upload = TRUE`) and still experimental — Breedbase's write endpoints don't always behave like the GUI uploads. When enabled it targets the **sandbox** `oat-sandbox.triticeaetoolbox.org` unless you set `target = "production"` in code \> settings.R \> load_settings()

See **`DESIGN.md`** for the architecture and **`EVALUATION.md`** for a step-by-step, function-by-function walkthrough.

## Prerequisites

- R with the packages: `tidyverse`, `here`, `yaml`, `readr`, `writexl`, `readxl`, `testthat`, and the `BrAPI` package (which ships the predefined `T3/Oat Sandbox` and `T3/Oat` connections).
- A T3/Oat account (the same login for the sandbox and production).
- If you want to use BrAPI for some functions, create a `.Renviron` file in the project root (it is gitignored). Use **either** a username/password **or** a token:\

```         
T3_USERNAME=your_username
T3_PASSWORD=your_password
# or, instead of the two above:
# T3_TOKEN=your_api_token
```

If neither is set, `connect_t3()` falls back to an **interactive login prompt**. Restart R after editing `.Renviron` so it is picked up.

## Inputs

We will often be working with accessions that are either or both heterogeneous or heterozygous. Thus, we want to track as specifically as possible the individuals that are used for crossing. That is why we want both accessions and seedlots in the accessions_list.csv file. The seedlots give more specificity. Two possibilities:

1.  You ran an experiment with a bulk, heterogeneous accession. We will have, for example, plots planted with F2:4 seed. The assumption is that there is no systematic genetic differentiation between seedlots of the accession. For example, if there were two reps of the accession, so two plots and two seedlots, there is no real difference between the seedlots. Choose one arbitrarily. The seedlots may exist already. Otherwise use T3 to make seedlots out of the experiment, with each plot becoming a seedlot.\
2.  You ran an experiment where accessions were represented by single plants and you are using seed from a single plant as crossing parents. For example, you did a freezing tolerance experiment on single plants. You want to make crosses among plants that survived. Now there is a systematic difference between two different plants of the accession, so you want to capture them separately. You have "plots" from the experiment (each plant was a plot), but crosses have to be made between accessions. To prepare for making crosses, you will have to do two things: Make accessions out of the plots of the experiment. These new accessions are selections from the accessions that went into the experiment. Name the new accessions accordingly (see the nomenclature section). Make seedlots out of the plots of the experiment. Then you will use those two to create the accessions_list.csv file. The two are redundant but it fits easily within the framework so let's not worry about redundancy.

Regardless of 1 or 2, when you plant pots in the crossing block experiment coming from an accession, the plant in one pot is different genetically from the plant in another pot, because of accession heterogeneity. Therefore, crosses will be tracked by plot within the crossing block, where each pot is designated as a plot. So if you plan on planting 10 pots of the accession for crossing, there will be 10 plots and crosses will be tracked by parental pot ≡ plot.

Copy the templates and edit them (the non-template filenames are gitignored and are what the scripts read by default):

```         
cp data/accession_list_template.csv data/accession_list.csv
cp data/cross_list_template.csv     data/cross_list.csv
```

### `data/accession_list.csv`

One row per parent accession + seedlot, in the order you want them planted:

``` csv
accession_name,seedlot_name,number_of_plots
Gerard 227,,1
NC20-4452,,2
NC20-4526,,1
```

- `accession_name` (required) — must match the accession name in T3.
- `seedlot_name` (optional) — leave blank to let the script pick the most recent seedlot using BrAPI; fill in to override. List the **same accession on several rows** with different seedlots to plant plots per seedlot.
- `number_of_plots` (optional, default 1) — how many plots to make for that accession/seedlot row. `NC20-4452` above becomes two plots. Omit the column entirely and every row gets one plot.

### `data/cross_list.csv`

One row per cross:

``` csv
cross_unique_id,female_parent,male_parent,cross_type,number_of_seeds,num_F2_per_seed
,ARSNY_2027_winter_crossing_block_Gerard227_PLOT_1,ARSNY_2027_winter_crossing_block_NC20-4452_PLOT_2,biparental,3,5
,ARSNY_2027_winter_crossing_block_NC20-4452_PLOT_3,ARSNY_2027_winter_crossing_block_NC20-4526_PLOT_4,biparental,5,5
```

- `cross_unique_id` (optional) — leave the whole column blank to auto-generate `ARSNY{YY}{W|S}{CCC}` ids; or fill in every row yourself (no mixing).
- `female_parent`, `male_parent` (required) — the **plot_name** of each parent, copied from the crossing-block file produced by `run_crossing_block()` (see `output/`).
- `cross_type` (required) — e.g. `biparental`.
- `number_of_seeds` (required) — seeds obtained from the cross; one F1 progeny is created per seed.
- `num_F2_per_seed` (optional) — how many F2 derived accessions to mint per seed. **Omit this whole column** to skip the F2 derived-accessions step entirely (no `F1_to_Accessions.xlsx` file, no F2 upload); crosses and F1 progenies still run. Leaving it out is fine when F2 counts aren't decided yet — add it and re-run later.

Edit [`config/params.yml`](config/params.yml) once per crossing cycle (each field is also documented inline in that file):

| Parameter | What it is |
|------------------------------------|------------------------------------|
| `trial_name` | Name of the crossing-block experiment (the greenhouse planting of the parents). |
| `log_of_crosses_made_name` | Name of the crossing experiment — the log of crosses made. |
| `season` | `W` (winter) or `S` (spring); used in cross ids `ARSNY{YY}{season}{CCC}`. |
| `year_code` | Two-digit year the cross is harvested/processed (planted fall `YY` → use `YY+1`). |
| `breeding_program`, `location` | The T3 breeding program and location the records belong to. |
| `year` | Trial/experiment year. |
| `description` | Free-text description written into the trial. |
| `planting_date` | Crossing-block planting date; keep it quoted `YYYY-MM-DD`. |
| `num_seed_per_plot` | Seeds sown per pot in the crossing block. |
| `design_type`, `trial_type`, `trial_stock_type` | Fixed crossing-block settings; rarely changed. |

Run/evaluate mode and the sandbox-vs-production target are **not** here — they are passed to `load_settings(mode=, target=)`.

## Running (from the RStudio console)

Source the bootstrap once, then run the two scripts in order. By default they are fully offline — they build the files in `output/` (using the `seedlot_name` column from your input) for you to upload by hand:

``` r
source(here::here("code", "settings.R"))
s <- load_settings("run")                 # or "evaluate" to step through

run_crossing_block(s)                      # builds {trial_name}_upload.xlsx
run_crosses(s)                             # builds the crosses/F1/F2 files
```

Then upload the files by hand — see [Uploading to T3](#uploading-to-t3-manual-via-the-gui).

Each script returns a list of every intermediate, so capture it to inspect afterwards: `r1 <- run_crossing_block(s)` then `r1$crossing_block`, `r1$seedlots`, etc.

Common variations:

- **Look up seedlots from T3** (instead of typing them in the input) — pass `get_seedlots = TRUE`: `run_crossing_block(s, get_seedlots = TRUE)`. This queries T3 for each accession's most recent seedlot (a login is needed).
- **Upload over BrAPI instead of by hand** (experimental) — pass `upload = TRUE`: `run_crossing_block(s, upload = TRUE)`. This POSTs to T3; the `output/` files are still written as a fallback.
- **Target production** — set it when loading settings: `s <- load_settings("run", target = "production")` (defaults to `sandbox`; applies to both the seedlot lookup and any BrAPI upload).
- **Evaluate vs. run mode** — `load_settings("evaluate")` steps you into each stage with the debugger and prints a `peek()` summary after each; `"run"` goes straight through, silently. Flip mid-session with `set_mode("run")` / `set_mode("evaluate")`. See `EVALUATION.md`.
- **Different input/params paths** — arguments to `load_settings()`: `accession_input=`, `cross_input=`, `config=`.

Running the individual stages instead of the scripts (recommended while evaluating) is covered in `EVALUATION.md`.

## Outputs

Written to `output/` (gitignored), named from `config/params.yml`:

| File | Corresponds to (SOP / template tab) |
|------------------------------------|------------------------------------|
| `{trial_name}_upload.xlsx` | Crossing_block_experiment template |
| `{log_of_crosses_made_name}_new_crosses.csv` | Upload_new_crosses |
| `{log_of_crosses_made_name}_field_crossing_data.xlsx` | Upload_field_crossing_data |
| `{log_of_crosses_made_name}_progenies.xlsx` | Upload_progenies |
| `{log_of_crosses_made_name}_F1_to_Accessions.xlsx` | F1_to_F2_accessions (only when `num_F2_per_seed` is present) |

All files are `.xlsx` except the new-crosses file (`.csv`), because their T3 upload dialogs require xls/xlsx. In the crossing-block file, `planting_date` is written as a text cell so Excel keeps it as `YYYY-MM-DD` (no `6/29/26` mutation).

## Uploading to T3 (manual, via the GUI) {#uploading-to-t3-manual-via-the-gui}

After building the files, upload them through the T3 web interface in this order. These steps mirror `docs/SOP – Accessions to Plants to Accessions.pdf`; the `{...}` names come from `config/params.yml`. URLs below use production (`oat.triticeaetoolbox.org`); swap in `oat-sandbox.triticeaetoolbox.org` to practice first.

**1. Upload the crossing-block experiment.** Go to **Manage \> Field Trials \> Upload Existing Trial** and upload `output/{trial_name}_upload.xlsx`. This creates the greenhouse planting of the parents, with one plot per seedlot row.

**2. Create the crossing experiment (the log of crosses).** Go to `https://oat.triticeaetoolbox.org/breeders/crosses/` (or **Manage \> Breeding program**) and click **[Add Crossing Experiment]**. Set the metadata:

- Name: `{log_of_crosses_made_name}` (e.g. `ARSNY_WOat_2027_crosses` for winter, `ARSNY_SOat_2027_crosses` for spring).
- Breeding program: **Intercropping Cooperative**
- Location: **Ithaca, NY**
- Year: **2027**
- Description: e.g. *Winter oat crossing efforts, planted fall 2026*

**3. Open the crossing experiment.** Refresh the page and, under the Intercropping Cooperative program, double-click **[{log_of_crosses_made_name}]** to open its detail page.

**4. Add the crosses.** Under the *Crossing Experiment Details* tab, click on the `Upload New Crosses` button and upload `output/{log_of_crosses_made_name}_new_crosses.csv` (columns `cross_unique_id`, `cross_combination`, `cross_type`, `female_parent`, `male_parent`). The `female_parent`/`male_parent` values are plot_names from the crossing block created in step 1.

**5. Add the seed counts.** Under the *Field Crossing Data* tab, click on the `Upload Field Crossing` button and upload `output/{log_of_crosses_made_name}_field_crossing_data.xlsx` (columns `cross_unique_id`, `Number of Seeds`). This file must be xls/xlsx — it already is, and the seed-count header is written exactly as `Number of Seeds` (with spaces) as this dialog requires.

**6. Upload the F1 progeny accessions.** Under the *Progenies and Family Names* tab, choose `Upload progeny names that are NOT in database`, and upload `output/{log_of_crosses_made_name}_progenies.xlsx` (columns `cross_unique_id`, `progeny_name`) — one progeny per seed.

**7. (Later) Upload the F2 derived accessions.** When you have F2 seed, go to **Manage \> Accessions** (`https://oat.triticeaetoolbox.org/breeders/accessions/`) and click **Add Derived Accessions**, uploading `output/{log_of_crosses_made_name}_F1_to_Accessions.xlsx` (columns `source_name`, `derived_accession_name`, `description`). This file is produced only when your cross list included `num_F2_per_seed`.

If you instead used `upload = TRUE` and a step reported "POST did not succeed", use the matching upload above as the fallback (`DESIGN.md` has the dialog-to-file mapping).

## Testing

Offline unit tests (no network) cover the naming conventions and every file builder against the template values:

``` sh
Rscript tests/testthat.R
```

## Troubleshooting

- **"Input file not found"** — copy the matching `*_template.csv` (the error prints the exact `cp` command).
- **"No seedlot found for: …"** — that accession has no seedlot in T3; add a `seedlot_name` override in `data/accession_list.csv`, or fix the accession name.
- **"Multiple seedlots found (chose most recent)"** — the recency pick is a heuristic (`createdDate`, else a year in the seedlot name). If it guessed wrong, set `seedlot_name` explicitly.
- **Login prompt keeps appearing** — `.Renviron` isn't being read; confirm it is in the project root and restart R.
- **A `... POST did not succeed` message** — Breedbase declined that write over BrAPI. The `output/` file is intact; upload it via the T3 GUI dialog.
- **"Crossing-block file not found"** — run `run_crossing_block()` first; `run_crosses()` reads that file to map parent plot_names to accession names.
- **A stage keeps dropping into the debugger** — you are in evaluate mode; run `set_mode("run")` (or `disarm_evaluation()`).
