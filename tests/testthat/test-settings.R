library(testthat)
source(here::here("code", "settings.R"))

test_that("run mode turns inspection off and arms nothing", {
  s <- load_settings("run")
  expect_equal(s$mode, "run")
  expect_false(s$inspect)
  expect_false(getOption("track_crosses.inspect"))
  expect_false(isdebugged(build_cross_files))
})

test_that("evaluate mode arms stages and disarm clears them", {
  s <- load_settings("evaluate")
  expect_true(s$inspect)
  expect_true(isdebugged(build_cross_files))
  expect_true(isdebugged(read_accession_list))
  disarm_evaluation()
  expect_false(isdebugged(build_cross_files))
  expect_false(isdebugged(read_accession_list))
})

test_that("load_settings validates target", {
  expect_error(load_settings("run", target = "prod"), "sandbox")
})

test_that("read_accession_list points at the template when input is missing", {
  s <- load_settings("run", accession_input = "data/does_not_exist.csv")
  expect_error(read_accession_list(s), "does_not_exist_template.csv")
})
