#' @title Find RS-visible sites that have no Landsat data
#'
#' @description
#' An RS-visible site can have no rows in the siteSR files even when every Earth
#' Engine task completed. This function compares the sites that were sent to
#' Earth Engine with the site ids in the collated files (before QA) and in the
#' QA'd files, across all missions and DSWE types, and assigns `flag_no_data`:
#'
#' - 0 = the site has data in at least one of the siteSR files
#' - 1 = no data were returned from Earth Engine for the site. This is mostly
#'   ocean and coastal sites: the hillshade and hill shadow masks in the pull
#'   use the MERIT DEM, which has no values over the ocean, so all pixels at
#'   these sites are masked. In a random sample of 1,000 of these sites from
#'   v2026-12-22, 993 had no MERIT DEM pixels within the site buffer.
#' - 2 = data were returned from Earth Engine, but no records passed QA
#'
#' Data are acquired at the extraction site, so the flag of the extraction site
#' applies to every site in its group.
#'
#' @param crosswalk targets object `c_site_crosswalk`, containing the columns
#' `siteSR_id` and `extraction_siteSR_id`
#' @param collated_files vector of file paths to the collated files (metadata
#' files are ignored)
#' @param qa_files vector of file paths to the QA'd feather files
#'
#' @returns a tibble with a row for every RS-visible site and the columns
#' `siteSR_id`, `extraction_siteSR_id` and `flag_no_data`
#'
find_sites_without_data <- function(crosswalk, collated_files, qa_files) {

  site_files <- collated_files[!grepl("metadata", basename(collated_files))]
  if (length(site_files) == 0 || length(qa_files) == 0) {
    stop("Collated site files and QA'd files are both needed to find sites ",
         "without data.", call. = FALSE)
  }

  # distinct extraction site ids in the files. Only the id column is read, and
  # Arrow finds the distinct values, so the files are not loaded into R
  collated_ids <- map(site_files, \(fp) {
    open_dataset(fp, format = if (grepl("\\.parquet$", fp)) "parquet" else "ipc") %>%
      # the site id is the end of system:index (as in `format_qa_chunk()`)
      transmute(siteSR_id = gsub("^.*_(NWIS|WQP|AM)_", "\\1_", `system:index`)) %>%
      distinct() %>%
      collect() %>%
      pull(siteSR_id)
  }) %>%
    unlist() %>%
    unique()

  qa_ids <- map(qa_files, \(fp) {
    open_dataset(fp, format = "ipc") %>%
      distinct(siteSR_id) %>%
      collect() %>%
      pull(siteSR_id)
  }) %>%
    unlist() %>%
    unique()

  # every id in the files should be an extraction site. If not, the files and
  # crosswalk are from different versions, or the ids were not parsed correctly,
  # and the flag would be wrong
  unknown <- setdiff(c(collated_ids, qa_ids), crosswalk$extraction_siteSR_id)
  if (length(unknown) > 0) {
    stop(length(unknown), " site id(s) in the Landsat files are not extraction ",
         "sites in the crosswalk (e.g. ", unknown[1], ").", call. = FALSE)
  }

  crosswalk %>%
    as_tibble() %>%
    transmute(siteSR_id,
              extraction_siteSR_id,
              flag_no_data = case_when(extraction_siteSR_id %in% qa_ids ~ 0L,
                                       extraction_siteSR_id %in% collated_ids ~ 2L,
                                       .default = 1L))

}
