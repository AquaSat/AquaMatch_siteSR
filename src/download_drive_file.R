#' @title Download files from Google Drive, checking that they are complete
#'
#' @description
#' Helpers for downloading files from Drive without leaving empty or partial
#' files behind. Previously, files were downloaded with
#' `try(drive_download(..., overwrite = FALSE))`, so a download that was
#' interrupted left a partial file that every later run skipped.
#'
#' - `drive_csvs()` filters a dribble to .csv files and adds each file's size on
#'   Drive (`drive_size`), keeping the most recently created file when names
#'   are duplicated (e.g. when a path-row was re-exported from GEE).
#' - `drive_sizes()` adds `drive_size` to a data frame of Drive `name` and `id`
#'   (e.g. a Drive id file saved in this repository).
#' - `download_drive_file()` downloads one file to a temporary name (up to 3
#'   attempts) and renames it when it matches its size on Drive. A local copy
#'   that already matches the size on Drive (in `directory` or one of
#'   `existing_dirs`) is used as is, so re-running a download does not download
#'   complete files again.
#' - `warn_empty()` drops files that are empty on Drive, with a warning.
#'
#' @param drive_contents dribble (from `googledrive::drive_ls()`), with the
#' `drive_resource` column
#' @param id_df data frame with the columns `name` and `id`
#' @param id,name,size Drive id, name, and size (bytes) of the file
#' @param directory local folder to download the file to
#' @param existing_dirs optional local folders to look in for a complete copy
#' of the file before downloading
#' @param files data frame with the columns `name` and `drive_size`
#'
#' @returns `drive_csvs()` and `drive_sizes()`: the data frame, with
#' `drive_size`. `download_drive_file()`: the local file path (in `directory`,
#' or in one of `existing_dirs` if a complete copy was found there).
#' `warn_empty()`: `files` without the empty files.
#'
#'
drive_csvs <- function(drive_contents) {
  drive_contents %>%
    filter(grepl("\\.csv$", name)) %>%
    mutate(drive_size = as.numeric(map_chr(drive_resource, \(r) as.character(r$size %||% NA))),
           created = map_chr(drive_resource, \(r) r$createdTime %||% NA_character_)) %>%
    arrange(name, desc(created)) %>%
    distinct(name, .keep_all = TRUE) %>%
    slice(order(name))
}


drive_sizes <- function(id_df) {
  if (nrow(id_df) == 0) return(mutate(id_df, drive_size = numeric(0)))
  info <- with_drive_quiet(drive_get(id = as_id(id_df$id)))
  info <- tibble(id = as.character(info$id),
                 drive_size = as.numeric(map_chr(info$drive_resource,
                                                 \(r) as.character(r$size %||% NA))))
  left_join(mutate(id_df, id = as.character(id)), info, by = "id")
}


download_drive_file <- function(id, name, size, directory, existing_dirs = NULL) {

  # use a complete local copy if there is one
  for (d in c(directory, existing_dirs)) {
    fp <- file.path(d, name)
    if (file.exists(fp) && isTRUE(file.size(fp) == size)) return(fp)
  }

  dir.create(directory, recursive = TRUE, showWarnings = FALSE)
  fp <- file.path(directory, name)
  # download to a temporary name, and rename when complete
  tmp <- paste0(fp, ".part")
  ok <- FALSE
  for (attempt in 1:3) {
    ok <- tryCatch({
      with_drive_quiet(drive_download(file = as_id(id), path = tmp, overwrite = TRUE))
      isTRUE(file.size(tmp) == size)
    }, error = function(e) {
      message("Download attempt ", attempt, " failed for ", name, ": ",
              conditionMessage(e))
      FALSE
    })
    if (ok) break
  }
  if (!ok) {
    unlink(tmp)
    stop("Could not download ", name, " from Drive (or it did not match its ",
         "size on Drive) after 3 attempts. Re-run the pipeline to try again.",
         call. = FALSE)
  }
  file.rename(tmp, fp)
  fp

}


warn_empty <- function(files) {
  empty <- files$name[files$drive_size %in% 0]
  if (length(empty) > 0) {
    warning(sprintf("Skipping %d empty file(s) on Drive:\n%s", length(empty),
                    paste(empty, collapse = "\n")),
            call. = FALSE)
  }
  files[!files$drive_size %in% 0, ]
}
