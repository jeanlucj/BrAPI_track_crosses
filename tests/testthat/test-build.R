library(testthat)
library(tidyverse)
source(here::here("code", "build_crossing_block.R"))
source(here::here("code", "build_cross_files.R"))

params <- list(
  trial_name = "ARSNY_2027_winter_crossing_block",
  log_of_crosses_made_name = "ARSNY_WOat_2027_crosses",
  season = "W", year_code = "27",
  breeding_program = "Intercropping Cooperative", location = "ITHNY",
  year = 2027, description = "Winter oat crossing block. Practice upload file",
  planting_date = "2026-06-29", num_seed_per_plot = 2,
  design_type = "CRD", trial_type = "crossing_block_trial",
  trial_stock_type = "accession"
)

accessions <- tibble(accession_name = c("Gerard 227", "NC20-4452", "NC20-4526",
                                        "NC20-4551", "PA7617-3658"))
seedlots <- accessions |> mutate(seedlot_name = paste0(accession_name, "-lot"))

test_that("crossing block has the template columns in order", {
  cb <- build_crossing_block(accessions, seedlots, params)
  expect_equal(names(cb), CROSSING_BLOCK_COLS)
  expect_equal(nrow(cb), 5)
  expect_equal(cb$plot_name[1],
               "ARSNY_2027_winter_crossing_block_Gerard227_PLOT_1")
  expect_equal(cb$trial_type[1], "crossing_block_trial")
  expect_equal(cb$plot_number, 1:5)
})

test_that("planting_date is plain YYYY-MM-DD text (xlsx keeps it as text)", {
  cb <- build_crossing_block(accessions, seedlots, params)
  expect_equal(cb$planting_date[1], params$planting_date)
  expect_false(any(startsWith(cb$planting_date, "'")))
})

test_that("an accession with several seedlots gets one plot per seedlot", {
  # NC20-4526 has two seedlots; every other accession has one.
  acc <- tibble(accession_name = c("Gerard 227", "NC20-4526", "NC20-4551"))
  sl <- tibble(
    accession_name = c("Gerard 227", "NC20-4526", "NC20-4526", "NC20-4551"),
    seedlot_name   = c("g-1", "c-529", "c-530", "s-1")
  )
  cb <- build_crossing_block(acc, sl, params)
  expect_equal(nrow(cb), 4)                       # one plot per seedlot, not 3 or 6
  expect_equal(cb$plot_number, 1:4)
  expect_equal(length(unique(cb$plot_name)), 4)   # no duplicated plot names
  two <- cb |> filter(accession_name == "NC20-4526")
  expect_equal(nrow(two), 2)
  expect_setequal(two$seedlot_name, c("c-529", "c-530"))
})

test_that("number_of_plots replicates a seedlot into that many plots", {
  acc <- tibble(accession_name = c("A", "B", "C"))
  sl <- tibble(accession_name = c("A", "B", "C"),
               seedlot_name   = c("A-1", "B-1", "C-1"),
               number_of_plots = c("1", "3", "2"))
  cb <- build_crossing_block(acc, sl, params)
  expect_equal(nrow(cb), 1 + 3 + 2)
  expect_equal(as.integer(table(cb$accession_name)[c("A", "B", "C")]), c(1L, 3L, 2L))
  expect_equal(cb$plot_number, 1:6)
  expect_equal(length(unique(cb$plot_name)), 6)
})

test_that("missing/blank/<1 number_of_plots defaults to one plot", {
  acc <- tibble(accession_name = c("A", "B"))
  sl <- tibble(accession_name = c("A", "B"),
               seedlot_name   = c("A-1", "B-1"),
               number_of_plots = c(NA, "0"))
  cb <- build_crossing_block(acc, sl, params)
  expect_equal(nrow(cb), 2)
})

test_that("duplicate accession rows in the accession list do not multiply plots", {
  # The seedlot table is the source of plots; a repeated accession row must not
  # cause a many-to-many blow-up.
  acc <- tibble(accession_name = c("A", "A", "B"))
  sl  <- tibble(accession_name = c("A", "A", "B"),
                seedlot_name   = c("A-1", "A-2", "B-1"))
  cb <- build_crossing_block(acc, sl, params)
  expect_equal(nrow(cb), 3)
  expect_equal(length(unique(cb$plot_name)), 3)
})

# A crossing-block map, used to resolve parent plot_names -> accessions.
cb <- build_crossing_block(accessions, seedlots, params)

cross_list <- tibble(
  cross_unique_id = NA_character_,
  female_parent = cb$plot_name[c(1, 2)],
  male_parent   = cb$plot_name[c(2, 3)],
  cross_type    = "biparental",
  number_of_seeds = c(3L, 5L),
  num_F2_per_seed = c(2L, 2L)
)

test_that("new crosses get auto ids and correct combinations", {
  nc <- build_new_crosses(cross_list, cb, params)
  expect_equal(nc$cross_unique_id, c("ARSNY27W001", "ARSNY27W002"))
  expect_equal(nc$cross_combination,
               c("Gerard 227/NC20-4452", "NC20-4452/NC20-4526"))
  expect_equal(names(nc),
               c("cross_unique_id", "cross_combination", "cross_type",
                 "female_parent", "male_parent"))
})

test_that("field crossing data carries the seed counts", {
  arts <- build_cross_files(cross_list, cb, params)
  expect_equal(arts$field_crossing_data$number_of_seeds, c(3L, 5L))
  expect_equal(names(arts$field_crossing_data),
               c("cross_unique_id", "number_of_seeds"))
})

test_that("progenies produce one row per seed with SS suffix", {
  arts <- build_cross_files(cross_list, cb, params)
  expect_equal(nrow(arts$progenies), 3 + 5)
  expect_equal(head(arts$progenies$progeny_name, 3),
               c("ARSNY27W00101", "ARSNY27W00102", "ARSNY27W00103"))
})

test_that("derived accessions add AAA per seed and match template shape", {
  arts <- build_cross_files(cross_list, cb, params)
  expect_equal(nrow(arts$derived), (3 + 5) * 2)
  expect_equal(names(arts$derived),
               c("source_name", "derived_accession_name", "description"))
  expect_equal(arts$derived$derived_accession_name[1:2],
               c("ARSNY27W00101001", "ARSNY27W00101002"))
  expect_match(arts$derived$description[1], "^F2 progeny derived from ")
})

test_that("omitting num_F2_per_seed skips the derived artifact", {
  no_f2 <- cross_list |> select(-num_F2_per_seed)
  arts <- build_cross_files(no_f2, cb, params)
  expect_null(arts$derived)
  # the other three artifacts are still produced
  expect_equal(nrow(arts$new_crosses), 2)
  expect_equal(nrow(arts$progenies), 3 + 5)
})

test_that("mixed blank/filled cross ids are rejected", {
  bad <- cross_list
  bad$cross_unique_id <- c("ARSNY27W001", NA)
  expect_error(build_new_crosses(bad, cb, params), "all blank")
})

test_that("unknown parent plot name is a clear error", {
  bad <- cross_list
  bad$female_parent[1] <- "not_a_plot"
  expect_error(build_new_crosses(bad, cb, params), "not in the crossing block")
})
