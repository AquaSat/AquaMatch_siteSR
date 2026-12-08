#' @title Read a feather or Parquet file
#'
#' @description
#' Reads a Parquet or feather (Arrow IPC) file, by file extension. The collated
#' files (-c-) are now Parquet files, but the collated files published for
#' v2026-10-29 and earlier are feather files, so the -d- functions that read
#' the collated files use this function.
#'
#' @param fp file path of the file to read
#' @param ... arguments passed to `arrow::read_parquet()` or
#' `arrow::read_ipc_file()` (e.g. `col_select`, `as_data_frame`)
#'
#' @returns the data, as from `arrow::read_parquet()` or `arrow::read_ipc_file()`
#'
#'
read_arrow_file <- function(fp, ...) {
  if (grepl("\\.parquet$", fp)) {
    arrow::read_parquet(fp, ...)
  } else {
    arrow::read_ipc_file(fp, ...)
  }
}
