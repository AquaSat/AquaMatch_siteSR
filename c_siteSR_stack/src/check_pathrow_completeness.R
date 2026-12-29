#' @title Check that every path-row was exported to Drive
#'
#' @description
#' The siteSR GEE pull sends tasks for each WRS path-row, and a task that fails
#' (or is never sent) leaves no file on Drive and no error in {targets}. This
#' function compares the files in the Drive export folder with what was sent to
#' EE. For both mission groups (LS457 and LS89), each path-row should have a
#' non-empty metadata file, and a non-empty site file for every chunk of sites
#' (the pull sends the sites of a path-row in chunks of `chunk_size`, numbered
#' from 0, so a path-row with 10,436 sites has chunks 0, 1, and 2). File names
#' are
#' `{proj}_metadata_{group}_C2_{path-row}_v{run_date}.csv` and
#' `{proj}_site_{group}_C2_SRST_{label}_{path-row}_{chunk}_v{run_date}.csv`.
#' Every chunk is checked because a path-row can have files for both mission
#' groups and still be missing a chunk (seen in testing), which a check of only
#' the presence of a site file would not find.
#'
#' @param drive_contents dribble of the GEE export folder on Drive
#' @param locations data frame of the sites sent to EE, with a row for each
#' site in each path-row and the column `WRS2_PR` (`c_siteSR_locs_filtered`)
#' @param yml data frame of the GEE run configuration (`b_yml`)
#' @param mission_groups mission groups that are exported for each path-row
#' @param chunk_size number of sites per chunk, as in
#' `process_dataframe_in_chunks()` in `run_siteSR_per_pathrow.py`
#' @param out_file optional file path; the missing files are written here (a
#' file with only the header if none are missing)
#'
#' @returns a tibble with a row for each path-row and mission group that is
#' missing the metadata file (`metadata`) or any site chunks (`site chunk(s) 1, 2`);
#' zero rows if the pull is complete.
#'
#'
check_pathrow_completeness <- function(drive_contents, locations, yml,
                                       mission_groups = c("LS457", "LS89"),
                                       chunk_size = 5000,
                                       out_file = NULL) {
  files <- drive_csvs(drive_contents) %>%
    filter(!is.na(drive_size), drive_size > 0)
  version <- paste0("_v", yml$run_date, ".csv")

  # site files that are on Drive, by mission group, path-row and chunk
  site_files <- files %>%
    filter(grepl("_site_", name)) %>%
    transmute(mission_group = str_extract(name, "LS457|LS89"),
              pathrow = str_extract(name, "(?<=_)\\d{6}(?=_\\d+_v)"),
              chunk = as.integer(str_extract(name, "(?<=_)\\d+(?=_v\\d{4}-)")))

  expected <- locations %>%
    count(pathrow = as.character(WRS2_PR), name = "n_sites") %>%
    mutate(n_chunks = ceiling(n_sites / chunk_size)) %>%
    expand_grid(mission_group = mission_groups)

  missing <- expected %>%
    mutate(has_metadata = map2_lgl(pathrow, mission_group,
                                   \(pr, g) any(grepl(paste0("_metadata_", g, "_C2_", pr, version, "$"),
                                                      files$name))),
           missing_chunks = pmap_chr(list(pathrow, mission_group, n_chunks),
                                     \(pr, g, k) {
                                       have <- site_files$chunk[site_files$pathrow == pr &
                                                                  site_files$mission_group == g]
                                       paste(setdiff(seq_len(k) - 1L, have), collapse = ", ")
                                     })) %>%
    filter(!has_metadata | missing_chunks != "") %>%
    mutate(missing = case_when(!has_metadata & missing_chunks != "" ~ paste0("metadata; site chunk(s) ", missing_chunks),
                               !has_metadata ~ "metadata",
                               .default = paste0("site chunk(s) ", missing_chunks))) %>%
    select(pathrow, mission_group, n_sites, missing)

  if (!is.null(out_file)) {
    write_csv(missing, out_file)
  }

  if (nrow(missing) > 0) {
    warning(nrow(missing), " path-row/mission group combination(s) in ",
            length(unique(missing$pathrow)), " path-row(s) are missing files on ",
            "Drive: ", paste(unique(missing$pathrow), collapse = ", "),
            call. = FALSE)
  }
  missing
}


#' @title Re-run the EE pull for path-rows missing from Drive
#'
#' @description
#' Re-sends the EE tasks for the path-rows that `check_pathrow_completeness()`
#' found incomplete (the whole path-row is re-sent, since a path-row is
#' sent as a unit and a failed
#' extraction, and the tasks for the other mission group are cheap) and waits for
#' the tasks to finish. The new files are written to the same export folder on
#' Drive. If a file with the same name is already in the folder, both copies stay
#' on Drive; downstream, `drive_csvs()` keeps the most recent copy.
#'
#' @param missing tibble from `check_pathrow_completeness()`
#' @param yml data frame of the GEE run configuration (`b_yml`)
#' @param wait_script path of the python script that waits for the tasks of this
#' run to finish
#'
#' @returns character vector of the path-rows that were re-run (empty if none
#' were missing)
#'
#'
rerun_missing_pathrows <- function(missing, yml,
                                   wait_script = "c_siteSR_stack/py/siteSR_wait_for_completion.py") {
  to_run <- sort(unique(missing$pathrow))
  if (length(to_run) == 0) return(character(0))

  message("Re-running ", length(to_run), " path-row(s) missing from Drive: ",
          paste(to_run, collapse = ", "))
  # `run_siteSR_per_pathrow()` is the same function used by `c_run_siteSR`
  walk(to_run, run_siteSR_per_pathrow)

  # wait for the tasks to finish
  reticulate::source_python(wait_script)
  to_run
}
