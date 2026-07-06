library(testthat)
source(here::here("code", "nomenclature.R"))

test_that("zero_pad pads to width", {
  expect_equal(zero_pad(87, 3), "087")
  expect_equal(zero_pad(3, 2), "03")
  expect_equal(zero_pad(c(1, 44), 3), c("001", "044"))
})

test_that("cross id follows ARSNY{YY}{W|S}{CCC}", {
  expect_equal(make_cross_id("27", "W", 87), "ARSNY27W087")
  expect_equal(make_cross_id("27", "W", 1:3),
               c("ARSNY27W001", "ARSNY27W002", "ARSNY27W003"))
  expect_error(make_cross_id("27", "X", 1))
})

test_that("progeny and derived names extend the cross id", {
  expect_equal(make_progeny_name("ARSNY27W087", 3), "ARSNY27W08703")
  expect_equal(make_derived_name("ARSNY27W08703", 44), "ARSNY27W08703044")
})

test_that("plot name strips spaces from the accession", {
  expect_equal(
    make_plot_name("ARSNY_2027_winter_crossing_block", "Gerard 227", 1),
    "ARSNY_2027_winter_crossing_block_Gerard227_PLOT_1"
  )
})
