#' @title Sort/collate QA'd Landsat data for data sharing
#'
#' @description
#' This function sorts large Landsat mission data sets (LS 5-8) into .csv data sets by
#' HUC2 and smaller Landsat mission data sets (LS4/9) into a single .csv file per
#' mission for data publication. With `file_type = "feather"`, the whole mission
#' and DSWE setting is written to a single lz4-compressed feather file instead
#' (the final siteSR feather files; `HUC2` must be NULL). All columns in the QA'd files are retained,
#' including the `pCount_*` mask diagnostic columns (e.g. `pCount_high_aero`,
#' `pCount_unreal_val`, `pCount_*_thresh`), which are sparsely populated by design.
#' (`pCount_ir_glint` is retained too: it is 0 for DSWE1 and DSWE3 and nearly
#' always 0 for DSWE1a, see `format_qa_chunk()`.)
#'
#' The QA'd data are keyed to the site that was sent to EE (the extraction site).
#' Here the data are back-joined to every RS-visible site in the extraction site's
#' group using `crosswalk`, so each visible `siteSR_id` has its own rows. The
#' extraction site is retained in `extraction_siteSR_id`, and
#' `flag_grouped_extraction` is 1 when more than one site was in the group
#' (0 otherwise). Site-level descriptors (huc2, grouping details, extraction site
#' flags) are in the site information file, not in these data.
#'
#' The QA'd file for the mission and DSWE setting (made by
#' `qa_and_document_LS()`) is streamed a chunk of rows at a time (see
#' stream_arrow_chunks.R), and each chunk is appended to the output, so memory use
#' does not grow with the size of the mission. When a HUC2 is given, rows are
#' first filtered (in Arrow, before they are loaded into R) to the extraction
#' sites whose group has a visible site in that HUC2. Rows are in the order of
#' the QA'd file, and within it, of `siteSR_id` within each chunk.
#'
#' @param qa_files vector of file paths to the QA'd feather files (one per
#' mission and DSWE setting)
#' @param qa_identifier date string formatted yyyy-mm-dd used to version the
#' qa process. This is set in the general configuration yaml under `qa_version`
#' @param mission_info data.frame/tibble/data.table containing the columns 'mission_id'
#' (e.g. 'LT05') and 'mission_names' (e.g. 'Landsat 5').
#' @param site_info targets object containing the siteSR site info with NHD info
#' @param crosswalk targets object `c_site_crosswalk`, containing the columns
#' `siteSR_id`, `extraction_siteSR_id`, and `n_sites_in_cluster`
#' @param dswe character string indicating the DSWE setting to filter the files
#' by.
#' @param HUC2 character string indicating the HUC2 the data belong to (NA for
#' sites without a HUC2). If NULL (default), all sites are kept.
#' @param out_dir directory to save the output file to (created if it doesn't
#' exist). Default: `d_qa_stack/export/`
#' @param qa_dir directory to save the count of rows in the published feather
#' file to (`{mission_id}_{DSWE}_published_rows.csv`, only for `file_type =
#' "feather"`; used by the bookdown). Default: `d_qa_stack/qa/`
#' @param file_type "csv" (default) or "feather". Feather files are named
#' `siteSR_{mission}_{DSWE}_{qa_identifier}.feather` (no "v" before the
#' date), and require `HUC2` to be NULL.
#'
#' @returns file path name where output file is stored, or NULL if there is no
#' QA'd file for the mission and DSWE setting. Silently saves a .csv or feather
#' file of the data in `out_dir`.
#'
sort_qa_Landsat_data <- function(qa_files,
                                 qa_identifier,
                                 mission_info,
                                 site_info,
                                 crosswalk,
                                 dswe,
                                 HUC2 = NULL,
                                 out_dir = "d_qa_stack/export/",
                                 file_type = "csv",
                                 qa_dir = "d_qa_stack/qa/") {

  file_type <- match.arg(file_type, c("csv", "feather"))
  if (file_type == "feather" && !is.null(HUC2)) {
    stop("Feather files are written for the whole mission and DSWE setting; `HUC2` must be NULL.")
  }

  mission_name <- str_replace(mission_info$mission_names, " ", "")

  # the QA'd file for this mission, DSWE setting and QA version
  fp <- qa_files[basename(qa_files) ==
                   paste0("siteSR_QA_", mission_name, "_", dswe, "_v",
                          qa_identifier, ".feather")]

  # quick reality check
  if (length(fp) == 1) {

    # make sure out_dir exists (several of these targets may run at once)
    dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

    # crosswalk of extraction site to all visible sites in its group, with the
    # HUC2 of the visible site (only used to split the files)
    crosswalk_lite <- crosswalk %>%
      transmute(siteSR_id,
                extraction_siteSR_id,
                flag_grouped_extraction = as.integer(n_sites_in_cluster > 1)) %>%
      left_join(tibble(siteSR_id = site_info$siteSR_id,
                       huc2 = str_sub(site_info$assigned_HUC, 1, 2)),
                by = "siteSR_id") %>%
      setDT()

    if (!is.null(HUC2)) {
      crosswalk_lite <- if (is.na(HUC2)) {
        crosswalk_lite[is.na(huc2)]
      } else {
        crosswalk_lite[huc2 == HUC2]
      }
    }
    crosswalk_lite[, huc2 := NULL]

    # extraction sites with a visible site in this HUC2
    extraction_ids <- Array$create(unique(crosswalk_lite$extraction_siteSR_id))

    # leading columns of the output
    lead_cols <- c("siteSR_id", "flag_grouped_extraction", "extraction_siteSR_id",
                   "dswe_filter", "mission", "sat_id", "date")

    # back-join a chunk of the data (keyed by extraction site) to all visible
    # sites in the group (in this HUC2)
    backjoin_chunk <- function(tbl, fp) {
      if (!is.null(HUC2)) {
        tbl <- tbl$Filter(call_function("is_in", tbl$GetColumnByName("siteSR_id"),
                                        options = list(value_set = extraction_ids,
                                                       skip_nulls = FALSE)))
      }
      dt <- as.data.frame(tbl)
      setDT(dt)
      n_extraction_sites <- uniqueN(dt$siteSR_id)
      setnames(dt, "siteSR_id", "extraction_siteSR_id")
      dt <- merge(dt, crosswalk_lite, by = "extraction_siteSR_id",
                  allow.cartesian = TRUE, sort = FALSE)
      if (is.null(HUC2) && uniqueN(dt$extraction_siteSR_id) < n_extraction_sites) {
        warning("Some extraction sites were not found in the crosswalk and were dropped.")
      }
      setorder(dt, siteSR_id)
      setcolorder(dt, c(lead_cols, setdiff(names(dt), lead_cols)))
      dt
    }

    # make a file path name
    save_to_fpn <- if (file_type == "feather") {
      file.path(out_dir,
                paste0("siteSR_", mission_name, "_", dswe, "_",
                       qa_identifier, ".feather"))
    } else {
      file.path(out_dir,
                paste0("siteSR_",
                       if (!is.null(HUC2)) {
                         if (is.na(HUC2)) "noHUC2_" else paste0("HUC2_", HUC2, "_")
                       },
                       mission_name,
                       "_",
                       dswe,
                       "_v",
                       qa_identifier,
                       ".csv"))
    }

    # stream the chunks into the output file
    if (file_type == "feather") {
      # count the rows of the published file (after the back-join to every
      # visible site in each group), so the bookdown can compare them with the
      # extraction-site counts of the QA summary
      n_published <- 0
      chunks <- chain_arrow_chunks(fp, function(tbl, fp) {
        dt <- backjoin_chunk(tbl, fp)
        n_published <<- n_published + nrow(dt)
        dt
      })
      stream_chunks_to_feather(chunks, save_to_fpn)
      dir.create(qa_dir, recursive = TRUE, showWarnings = FALSE)
      write_csv(tibble(mission_id = mission_info$mission_id,
                       dswe = dswe,
                       published_rows = n_published),
                file.path(qa_dir, paste0(mission_info$mission_id, "_", dswe,
                                         "_published_rows.csv")))
    } else {
      chunks <- chain_arrow_chunks(fp, backjoin_chunk)
      stream_chunks_to_csv(chunks, save_to_fpn)
    }

    return(save_to_fpn)

  }

}
