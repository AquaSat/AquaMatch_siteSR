#' @title Download and collate the raw GEE files from Drive
#'
#' @description
#' The siteSR GEE pull exports thousands of .csv files to Drive: scene metadata
#' files, and site files per mission group (LS457, LS89), WRS path-row, and
#' chunk of sites. Each site file summarizes all DSWE variants (e.g.
#' siteSR_site_LS89_C2_SRST_DSWEcombo1-1a_029027_0_v2026-12-22.csv), with
#' the columns for each variant prefixed with the variant name and two
#' underscores (e.g. "DSWE1a__med_Blue").
#'
#' These functions download the raw files one at a time, add their rows to the
#' collated files, and delete each raw file once its rows are read, so that the
#' raw files (~139 GB for v2026-12-22) are never all on disk at once. Collated
#' files are zstd-compressed Parquet files saved in
#' `c_siteSR_stack/mid/{run_date}/`: one metadata file per mission group, and
#' one site file per mission, first two digits of the WRS path, and DSWE
#' variant. Downloads are temporarily saved in
#' `c_siteSR_stack/down/{run_date}/{label}/`, which is emptied when each
#' function is done. If a complete copy of a raw file (same size as on Drive)
#' is already in `c_siteSR_stack/down/{run_date}/{LS457, LS89, metadata}/`
#' (where raw files were downloaded in earlier versions of this workflow), it is
#' read from there and not deleted.
#'
#' Downloads are checked against the size of the file on Drive (see
#' `download_drive_file()` in src/download_drive_file.R), the most recent file
#' is used when names are duplicated on Drive, empty files on Drive are skipped
#' with a warning, and collation stops if a file's columns differ from the
#' other files'. Metadata files with only line breaks (exported by EE when no
#' scenes match the path-row and mission group) are also skipped with a warning.
#'
#' - `collate_metadata_from_drive()` collates the metadata files for a mission
#'   group (these are small, so are read in memory).
#' - `collate_sites_from_drive()` collates the site files for a mission group
#'   and first two digits of the WRS path, streaming rows into the collated
#'   files in row groups of `rows_per_group` rows.
#'
#' Site files are read with the Arrow .csv reader with the same column types as
#' in previous versions (`system:index` as text, all other columns as numbers).
#' For each DSWE variant, the columns shared by all variants and the variant's
#' columns (without the prefix) are kept, in export order, and site-scenes
#' without a summary for the variant (no `med_Blue`) are dropped. A `source`
#' column holds the name of the per-variant file that previous versions made
#' when splitting the site files (e.g.
#' siteSR_site_LS89_C2_SRST_DSWE1_029027_0_v2026-12-22.csv). Site files
#' already exported per variant (e.g. "_DSWE1_") are collated as they are.
#'
#' @param drive_contents dribble of the GEE export folder on Drive
#' (`c_siteSR_contents`)
#' @param mission_group mission group, "LS457" or "LS89"
#' @param WRS_prefix first two digits of the WRS path (e.g. "02")
#' @param dswe character vector of DSWE variants to collate (e.g.
#' c("DSWE1", "DSWE1a"))
#' @param yml data frame of the GEE run configuration (`b_yml`)
#' @param rows_per_group number of rows per Parquet row group. Larger row
#' groups compress slightly better but are held in memory until written: up to
#' one row group per mission and DSWE variant at a time.
#' @param depends target object; any target that must be run prior to this
#' function. Defaults to NULL.
#'
#' @returns The file paths of the collated files.
#'
#'

# temporary download folder for a collation target, emptied on exit of the
# calling function
make_download_dir <- function(yml, label, envir = parent.frame()) {
  directory <- file.path("c_siteSR_stack/down", yml$run_date, label)
  unlink(directory, recursive = TRUE)
  dir.create(directory, recursive = TRUE)
  withr::defer(unlink(directory, recursive = TRUE), envir = envir)
  directory
}


# folders where raw files were downloaded in earlier versions of this workflow
legacy_download_dirs <- function(yml) {
  file.path("c_siteSR_stack/down", yml$run_date, c("LS457", "LS89", "metadata"))
}


collate_metadata_from_drive <- function(drive_contents,
                                        mission_group,
                                        yml,
                                        depends = NULL) {

  files <- drive_csvs(drive_contents) %>%
    filter(grepl("metadata", name), grepl(mission_group, name))
  if (nrow(files) == 0) {
    stop("No ", mission_group, " metadata files in the GEE export folder on Drive.",
         call. = FALSE)
  }
  files <- warn_empty(files)

  out_dir <- file.path("c_siteSR_stack/mid", yml$run_date)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  out_fp <- file.path(out_dir,
                      paste0(yml$proj, "_collated_metadata_", mission_group,
                             "_", yml$run_date, ".parquet"))
  download_dir <- make_download_dir(yml, paste0("metadata_", mission_group))

  drive_auth(email = yml$google_email)
  local_drive_quiet()

  # metadata is small relative to site data, so read in memory with
  # data.table, deleting each downloaded file once read
  data_mg <- rbindlist(
    map(seq_len(nrow(files)), \(i) {
      fp <- download_drive_file(files$id[i], files$name[i], files$drive_size[i],
                                download_dir,
                                existing_dirs = legacy_download_dirs(yml))
      # when no scenes match a path-row and mission group (e.g. all are above
      # the cloud threshold), EE exports a metadata file with only line breaks
      # (2 bytes, without a header), so there is nothing to collate
      if (file.size(fp) < 100 && !any(grepl("\\S", readLines(fp, warn = FALSE)))) {
        warning("No scenes in metadata file '", files$name[i], "', skipping.",
                call. = FALSE)
        if (dirname(fp) == download_dir) unlink(fp)
        return(NULL)
      }
      # an unreadable metadata file must not be skipped: QA drops all data from
      # scenes without metadata, so stop and name the file
      data <- tryCatch(fread(fp),
                       error = function(e) {
                         stop("Could not read metadata file '", files$name[i],
                              "': ", conditionMessage(e), call. = FALSE)
                       })
      if (dirname(fp) == download_dir) unlink(fp)
      data
    }),
    use.names = TRUE, fill = TRUE)

  # write to a temporary name, and rename when complete
  write_parquet(data_mg, paste0(out_fp, ".part"),
                compression = "zstd", compression_level = 3,
                chunk_size = 5e5)
  file.rename(paste0(out_fp, ".part"), out_fp)

  out_fp

}


collate_sites_from_drive <- function(drive_contents,
                                     mission_group,
                                     WRS_prefix,
                                     dswe,
                                     yml,
                                     rows_per_group = 5e5,
                                     depends = NULL) {

  # site files for this mission group and WRS path prefix (anchored to the
  # 6-digit WRS path-row in the file name)
  files <- drive_csvs(drive_contents) %>%
    filter(!grepl("metadata", name),
           grepl(mission_group, name),
           grepl(paste0("_", WRS_prefix, "[0-9]{4}_"), name))
  if (nrow(files) == 0) {
    warning("No ", mission_group, " site files for WRS paths beginning with ",
            WRS_prefix, " in the GEE export folder on Drive.", call. = FALSE)
    return(character(0))
  }
  files <- warn_empty(files)

  missions <- if (mission_group == "LS457") c("LT04", "LT05", "LE07") else c("LC08", "LC09")

  out_dir <- file.path("c_siteSR_stack/mid", yml$run_date)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  out_fp <- function(m, v) {
    file.path(out_dir,
              paste0(yml$proj, "_collated_sites_", m, "_", WRS_prefix, "_", v,
                     "_", yml$run_date, ".parquet"))
  }
  download_dir <- make_download_dir(yml, paste0(mission_group, "_", WRS_prefix))

  # one output per mission and DSWE variant: rows are buffered until a row
  # group is full, then written to a Parquet file with a temporary name
  outputs <- new.env()
  for (m in missions) for (v in dswe) {
    outputs[[paste(m, v)]] <- list(fp = out_fp(m, v), buffer = list(), rows = 0,
                                   writer = NULL, sink = NULL)
  }
  # column names for each variant, from the first file (all files should match)
  variant_cols <- list()

  flush <- function(key) {
    o <- outputs[[key]]
    if (o$rows == 0) return(invisible(NULL))
    tbl <- do.call(concat_tables, o$buffer)
    if (is.null(o$writer)) {
      o$sink <- FileOutputStream$create(paste0(o$fp, ".part"))
      o$writer <- ParquetFileWriter$create(
        tbl$schema, o$sink,
        properties = ParquetWriterProperties$create(column_names = names(tbl),
                                                    compression = "zstd",
                                                    compression_level = 3))
    }
    o$writer$WriteTable(tbl, chunk_size = o$rows)
    o$buffer <- list()
    o$rows <- 0
    outputs[[key]] <- o
    invisible(NULL)
  }

  # if the function stops, close any open files and remove partial outputs
  done <- FALSE
  on.exit({
    if (!done) {
      for (key in ls(outputs)) {
        o <- outputs[[key]]
        if (!is.null(o$sink)) try(o$sink$close(), silent = TRUE)
        unlink(paste0(o$fp, ".part"))
      }
    }
  }, add = TRUE)

  drive_auth(email = yml$google_email)
  local_drive_quiet()

  for (i in seq_len(nrow(files))) {

    name <- files$name[i]
    fp <- download_drive_file(files$id[i], name, files$drive_size[i],
                              download_dir,
                              existing_dirs = legacy_download_dirs(yml))

    # read with the column types used in previous versions: index is a string,
    # everything else is numeric. The file is read a block of rows at a time
    # (~64 MB of text), so memory use does not grow with the size of the file.
    header <- names(fread(fp, nrows = 0))
    csv_schema <- arrow::schema(
      c(list(field("system:index", utf8())),
        lapply(setdiff(header, "system:index"), \(col) field(col, float64())))
    )
    reader <- open_dataset(fp, format = "csv", schema = csv_schema,
                           read_options = list(block_size = 64 * 1024^2,
                                               skip_rows = 1, # header is supplied by the schema
                                               column_names = header)) %>%
      as_record_batch_reader()

    combined <- grepl("_DSWEcombo", name)
    file_variants <- if (combined) {
      paste0("DSWE", str_split_1(str_extract(name, "(?<=_DSWEcombo)[^_]+"), "-"))
    } else {
      str_extract(name, "(?<=_)DSWE[0-9a]+(?=_)")
    }

    while (!is.null(batch <- reader$read_next_batch())) {

      raw <- arrow_table(batch)

      for (v in intersect(file_variants, dswe)) {

        if (combined) {
          # shared columns and this variant's columns, in export order
          is_variant <- grepl("^DSWE[0-9a]+__", header)
          keep <- header[!is_variant | startsWith(header, paste0(v, "__"))]
          tbl <- raw[, keep]
          tbl <- tbl$RenameColumns(sub(paste0("^", v, "__"), "", keep))
          # drop site-scenes without a summary for this variant
          tbl <- tbl$Filter(call_function("is_valid", tbl$GetColumnByName("med_Blue")))
          source_name <- str_replace(name, "_DSWEcombo[^_]+_", paste0("_", v, "_"))
        } else {
          tbl <- raw
          source_name <- name
        }

        # every file should have the same columns as the first one; reorder if
        # they are in a different order, and stop if they differ
        if (is.null(variant_cols[[v]])) {
          variant_cols[[v]] <- names(tbl)
        } else if (!identical(names(tbl), variant_cols[[v]])) {
          if (!setequal(names(tbl), variant_cols[[v]])) {
            stop("The columns of ", name, " (", v, ") differ from those of the ",
                 "other ", mission_group, " site files for WRS paths beginning ",
                 "with ", WRS_prefix, ".", call. = FALSE)
          }
          tbl <- tbl[, variant_cols[[v]]]
        }

        tbl$source <- rep(source_name, tbl$num_rows)

        # route rows to the output for their mission (from system:index)
        row_mission <- str_extract(as.vector(tbl$GetColumnByName("system:index")),
                                   "L[TEMC]0[4-9]")
        for (m in missions) {
          rows <- which(row_mission == m)
          if (length(rows) == 0) next
          key <- paste(m, v)
          o <- outputs[[key]]
          o$buffer[[length(o$buffer) + 1L]] <- tbl[rows, ]
          o$rows <- o$rows + length(rows)
          outputs[[key]] <- o
          if (o$rows >= rows_per_group) flush(key)
        }

      }

    }

    # free the Arrow memory of this file before reading the next (R does not
    # see Arrow memory, so would not otherwise collect it promptly), then
    # delete the downloaded file (but not a copy from an earlier download)
    reader <- NULL
    batch <- NULL
    raw <- NULL
    tbl <- NULL
    gc()
    if (dirname(fp) == download_dir) unlink(fp)

  }

  # write what is left, close the files, and give them their final names
  for (m in missions) for (v in dswe) {
    key <- paste(m, v)
    flush(key)
    o <- outputs[[key]]
    if (is.null(o$writer)) {
      # no rows for this mission: write an empty file with the right columns so
      # downstream targets find every expected output
      if (is.null(variant_cols[[v]])) {
        stop("No ", v, " data in the ", mission_group, " site files for WRS ",
             "paths beginning with ", WRS_prefix, ".", call. = FALSE)
      }
      empty <- arrow::schema(
        c(list(field("system:index", utf8())),
          lapply(setdiff(variant_cols[[v]], "system:index"), \(col) field(col, float64())),
          list(field("source", utf8())))
      )
      write_parquet(Table$create(schema = empty), paste0(o$fp, ".part"),
                    compression = "zstd", compression_level = 3)
    } else {
      o$writer$Close()
      o$sink$close()
    }
    file.rename(paste0(o$fp, ".part"), o$fp)
  }
  done <- TRUE

  sort(map_chr(ls(outputs), \(key) outputs[[key]]$fp))

}
