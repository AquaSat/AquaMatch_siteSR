# Targets list to QA the Landsat stacks at WQP/NWIS site locations

# Source targets functions ------------------------------------------------

tar_source(files = "d_qa_stack/src/")


# Define {targets} workflow -----------------------------------------------

# This group runs completely or downloads existing files based on the general
# configuration setting `run_QA`:
#
# - TRUE: the collated files from the -c- group are QA'd locally, streaming the
#   QA'd data into one QA'd file per mission and DSWE type
#   (`d_qa_stack/qa/[qa_version]/`), which are then back-joined to every RS-visible site
#   and written to the final siteSR feather files (one per mission and DSWE
#   type) and scene-level metadata exports in `d_qa_stack/out/[qa_version]/`, along with the
#   site information file. In admin updates (`share_to_Drive`), the data are also
#   sorted into .csv files (by HUC2 for Landsat 5, 7, 8) that are not uploaded. In admin updates, the feather files, metadata and site
#   information file are sent to Drive and their Drive ids are saved in
#   `d_qa_stack/out/` (the id files are not in the version folder).
# - FALSE: the published siteSR files for `qa_version` are downloaded to
#   `d_qa_stack/out/[qa_version]/`.

if (config::get(config = general_config)$run_QA) {

  # target objects in workflow
  d_qa_stack <- list(

    tar_target(
      name = d_check_dir_structure,
      command = {
        # make directories if needed
        # the files made in this group are in folders labeled with `qa_version`
        directories = c(file.path("d_qa_stack/qa", d_qa_version_identifier),
                        file.path("d_qa_stack/out", d_qa_version_identifier),
                        file.path("d_qa_stack/export", d_qa_version_identifier))
        walk(directories, function(dir) {
          dir.create(dir, recursive = TRUE, showWarnings = FALSE)
        })
      },
      cue = tar_cue("always"),
      deployment = "main",
    ),

    # get the appropriate date for the qa'd files
    tar_target(
      name = d_qa_version_identifier,
      command = siteSR_config$qa_version
    ),

    tar_target(
      name = d_mission_identifiers,
      command = tibble(mission_id = c("LT04", "LT05", "LE07", "LC08", "LC09"),
                       mission_names = c("Landsat 4", "Landsat 5", "Landsat 7", "Landsat 8", "Landsat 9"))
    ),

    # set dswe types
    tar_target(
      name = d_dswe_types,
      command = {
        dswe = NULL
        if (grepl("1", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE1")
        }
        if (grepl("1a", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE1a")
        }
        if (grepl("3", b_yml$DSWE_setting)) {
          dswe = c(dswe, "DSWE3")
        }
        dswe
      }
    ),

    tar_files(
      name = d_metadata_files,
      command = c_collated_siteSR_files %>%
        .[grepl("metadata", .)]
    ),

    # QA each mission and DSWE type like we do with lakeSR, streaming the QA'd
    # data straight into a single QA'd file per mission and DSWE type (keyed to
    # the extraction site)
    tar_target(
      name = d_qa_Landsat_files,
      command = {
        d_check_dir_structure
        qa_and_document_LS(mission_info = d_mission_identifiers,
                           dswe = d_dswe_types,
                           metadata_files = d_metadata_files,
                           collated_files = c_collated_siteSR_files,
                           qa_identifier = d_qa_version_identifier,
                           out_dir = file.path("d_qa_stack/qa", d_qa_version_identifier))
      },
      packages = c("arrow", "data.table", "tidyverse", "viridis", "stringi"),
      pattern = cross(d_mission_identifiers, d_dswe_types),
      # `format = "file"` tracks the contents of the file, so that the targets that
      # use it are re-run when it is remade with the same name (same `qa_version`)
      format = "file",
      deployment = "main" # these are huge, so make sure this runs solo
    ),

    # the final siteSR feather files: the QA'd data back-joined to every visible
    # site, one file per mission and DSWE type (not split by HUC2)
    tar_target(
      name = d_Landsat_feather_files,
      command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                     qa_identifier = d_qa_version_identifier,
                                     mission_info = d_mission_identifiers,
                                     site_info = a_sites_with_NHD_info,
                                     crosswalk = c_site_crosswalk,
                                     dswe = d_dswe_types,
                                     file_type = "feather",
                                     out_dir = file.path("d_qa_stack/out",
                                                         d_qa_version_identifier),
                                     qa_dir = file.path("d_qa_stack/qa",
                                                        d_qa_version_identifier)),
      pattern = cross(d_mission_identifiers, d_dswe_types),
      format = "file",
      packages = c("data.table", "tidyverse", "arrow", "stringi"),
      deployment = "main" # these are huge, so make sure this runs solo
    ),

    # metadata
    tar_target(
      name = d_Landsat_metadata_formatted,
      command = prep_LS_metadata_for_export(file = d_metadata_files,
                                            file_type = "csv",
                                            gee_identifier = b_yml$run_date,
                                            qa_identifier = d_qa_version_identifier,
                                            out_path = file.path("d_qa_stack/out",
                                                                 d_qa_version_identifier)),
      pattern = map(d_metadata_files),
      format = "file",
      packages = c("data.table", "tidyverse", "arrow", "stringi")
    ),

    # flag the RS-visible sites that have no data in the siteSR files, either
    # because nothing was returned from Earth Engine (mostly ocean and coastal
    # sites, see find_sites_without_data()) or because no records passed QA
    tar_target(
      name = d_site_data_flags,
      command = find_sites_without_data(crosswalk = c_site_crosswalk,
                                        collated_files = c_collated_siteSR_files,
                                        qa_files = d_qa_Landsat_files),
      packages = c("tidyverse", "arrow"),
      deployment = "main" # arrow uses multiple cores
    ),

    # site information for all sites compiled upstream, with a flag for whether
    # the site is RS-visible, a flag for whether RS-visible sites have no data
    # (NA for sites that are not RS-visible), and the grouping/extraction site information for the
    # visible sites. This is the companion to the pull data, which are not
    # annotated with site-level information.
    tar_target(
      name = d_site_info,
      command = {
        a_sites_with_NHD_info %>%
          mutate(huc2 = str_sub(assigned_HUC, 1, 2),
                 flag_RS_visible = as.integer(siteSR_id %in% c_site_crosswalk$siteSR_id)) %>%
          left_join(c_site_crosswalk, by = "siteSR_id") %>%
          mutate(flag_grouped_extraction = as.integer(n_sites_in_cluster > 1)) %>%
          left_join(d_site_data_flags %>% select(siteSR_id, flag_no_data),
                    by = "siteSR_id") %>%
          relocate(siteSR_id, flag_RS_visible, flag_no_data, huc2)
      }
    ),

    tar_target(
      name = d_site_info_file,
      command = {
        d_check_dir_structure
        fp <- file.path("d_qa_stack/out", d_qa_version_identifier,
                        paste0("siteSR_site_information_v", d_qa_version_identifier, ".csv"))
        write_csv(d_site_info, fp)
        fp
      },
      format = "file",
      packages = "tidyverse"
    )

  )

  # Admin updates only: the .csv files sorted by HUC2 -----------------------
  # (Landsat 4 and 9 are single files). These are only used for the admin update
  # (the EDI publication) and are not uploaded to Drive.

  if (config::get(config = general_config)$share_to_Drive) {

    d_qa_stack <- c(d_qa_stack, list(

      # create a list of HUC2's to map over (all RS-visible sites, since the data
      # are back-joined to every visible site)
      tar_target(
        name = d_unique_huc2,
        command = {
          a_sites_with_NHD_info %>%
            filter(siteSR_id %in% c_site_crosswalk$siteSR_id) %>%
            distinct(huc2 = str_sub(assigned_HUC, 1, 2)) %>%
            pull(huc2)
        }
      ),

      # back-join the QA'd data to every visible site and sort into .csv files:
      # Landsat 4 is small enough for a single file
      tar_target(
        name = d_Landsat4_collated_data,
        command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                       qa_identifier = d_qa_version_identifier,
                                       mission_info = d_mission_identifiers %>%
                                         filter(mission_names == "Landsat 4"),
                                       site_info = a_sites_with_NHD_info,
                                       crosswalk = c_site_crosswalk,
                                       dswe = d_dswe_types,
                                       out_dir = file.path("d_qa_stack/export",
                                                           d_qa_version_identifier)),
        pattern = map(d_dswe_types),
        format = "file",
        packages = c("data.table", "tidyverse", "arrow", "stringi")
      ),

      # Landsat 5, 7, 8 need to be separated by HUC2
      tar_target(
        name = d_collated_Landsat5_by_huc2,
        command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                       qa_identifier = d_qa_version_identifier,
                                       mission_info = d_mission_identifiers %>%
                                         filter(mission_names == "Landsat 5"),
                                       site_info = a_sites_with_NHD_info,
                                       crosswalk = c_site_crosswalk,
                                       dswe = d_dswe_types,
                                       HUC2 = d_unique_huc2,
                                       out_dir = file.path("d_qa_stack/export",
                                                           d_qa_version_identifier)),
        pattern = cross(d_dswe_types, d_unique_huc2),
        format = "file",
        packages = c("data.table", "tidyverse", "arrow", "stringi"),
        deployment = "main" # each worker would load all site info
      ),

      tar_target(
        name = d_collated_Landsat7_by_huc2,
        command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                       qa_identifier = d_qa_version_identifier,
                                       mission_info = d_mission_identifiers %>%
                                         filter(mission_names == "Landsat 7"),
                                       site_info = a_sites_with_NHD_info,
                                       crosswalk = c_site_crosswalk,
                                       dswe = d_dswe_types,
                                       HUC2 = d_unique_huc2,
                                       out_dir = file.path("d_qa_stack/export",
                                                           d_qa_version_identifier)),
        pattern = cross(d_dswe_types, d_unique_huc2),
        format = "file",
        packages = c("data.table", "tidyverse", "arrow", "stringi"),
        deployment = "main" # each worker would load all site info
      ),

      tar_target(
        name = d_collated_Landsat8_by_huc2,
        command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                       qa_identifier = d_qa_version_identifier,
                                       mission_info = d_mission_identifiers %>%
                                         filter(mission_names == "Landsat 8"),
                                       site_info = a_sites_with_NHD_info,
                                       crosswalk = c_site_crosswalk,
                                       dswe = d_dswe_types,
                                       HUC2 = d_unique_huc2,
                                       out_dir = file.path("d_qa_stack/export",
                                                           d_qa_version_identifier)),
        pattern = cross(d_dswe_types, d_unique_huc2),
        format = "file",
        packages = c("data.table", "tidyverse", "arrow", "stringi"),
        deployment = "main" # each worker would load all site info
      ),

      # Landsat 9 is small enough to be a single file.
      tar_target(
        name = d_Landsat9_collated_data,
        command = sort_qa_Landsat_data(qa_files = d_qa_Landsat_files,
                                       qa_identifier = d_qa_version_identifier,
                                       mission_info = d_mission_identifiers %>%
                                         filter(mission_names == "Landsat 9"),
                                       site_info = a_sites_with_NHD_info,
                                       crosswalk = c_site_crosswalk,
                                       dswe = d_dswe_types,
                                       out_dir = file.path("d_qa_stack/export",
                                                           d_qa_version_identifier)),
        pattern = map(d_dswe_types),
        format = "file",
        packages = c("data.table", "tidyverse", "arrow", "stringi")
      )

    ))

  }

  # Admin updates only: send the siteSR files to Drive ----------------------

  if (config::get(config = general_config)$share_to_Drive) {

    d_qa_stack <- c(d_qa_stack, list(

      tar_target(
        name = d_check_Drive_siteSR_folder,
        command =  {
          check_drive_parent_folder
          parent_folder <- siteSR_config$drive_project_folder
          version_path <- paste0(siteSR_config$drive_project_folder,
                                 paste0("siteSR_qa_v", d_qa_version_identifier, "/"))
          tryCatch({
            drive_auth(siteSR_config$google_email)
            drive_ls(version_path)
          }, error = function(e) {
            # if there is an error, the version folder does not exist yet
            drive_mkdir(path = parent_folder, name = paste0("siteSR_qa_v", d_qa_version_identifier))
          })
          return(version_path)
        },
        packages = "googledrive",
        cue = tar_cue("always")
      ),

      # the final siteSR feather files (one per mission and DSWE type) go to the
      # same Drive folder, with their Drive ids in a separate file so that
      # `run_QA: FALSE` downloads only the .csv files listed above
      tar_files(
        name = d_feather_files_to_share,
        command = as.vector(c(d_Landsat_feather_files, d_site_info_file, d_Landsat_metadata_formatted))
      ),

      tar_target(
        name = d_send_feather_files_to_Drive,
        command = export_single_file(file_path = d_feather_files_to_share,
                                     drive_path = d_check_Drive_siteSR_folder,
                                     google_email = siteSR_config$google_email),
        packages = c("tidyverse", "googledrive"),
        pattern = map(d_feather_files_to_share),
        deployment = "main"
      ),

      tar_target(
        name = d_save_feather_drive_info,
        command = {
          d_check_dir_structure
          drive_ids <- d_send_feather_files_to_Drive %>%
            select(name, id)
          write_csv(drive_ids,
                    paste0("d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v",
                           d_qa_version_identifier,
                           ".csv"))
          drive_ids
        },
        packages = c("tidyverse", "googledrive"),
        cue = tar_cue("always")
      )

    ))

  }

} else {

  d_qa_stack <- list(

    tar_target(
      name = d_check_dir_structure,
      command = {
        # make directories if needed
        # the published files are downloaded to a folder labeled with `qa_version`
        directories = c(file.path("d_qa_stack/out", siteSR_config$qa_version))
        walk(directories, function(dir) {
          dir.create(dir, recursive = TRUE, showWarnings = FALSE)
        })
      },
      cue = tar_cue("always"),
      deployment = "main",
    ),

    # get the appropriate date for the qa'd files
    tar_target(
      name = d_qa_version_identifier,
      command = siteSR_config$qa_version
    ),

    # Drive ids of the published siteSR files
    tar_file_read(
      name = d_save_siteSR_drive_info,
      command = paste0("d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v",
                       siteSR_config$qa_version,
                       ".csv"),
      read = read_csv(!!.x),
      cue = tar_cue("always")
    ),

    tar_target(
      name = d_retrieve_siteSR_files,
      command = {
        d_check_dir_structure
        retrieve_data(id_df = d_save_siteSR_drive_info,
                      local_folder = file.path("d_qa_stack/out", d_qa_version_identifier),
                      google_email = siteSR_config$google_email,
                      version_date = d_qa_version_identifier)
      },
      pattern = map(d_save_siteSR_drive_info),
      packages = c("tidyverse", "googledrive")
    ),

    # get a list of the siteSR files
    tar_files(
      name = d_siteSR_files,
      command = {
        d_retrieve_siteSR_files
        # the downloaded files, by name, so that any files made locally for
        # this version are not also listed
        d_save_siteSR_drive_info %>%
          filter(grepl(d_qa_version_identifier, name, fixed = TRUE)) %>%
          pull(name) %>%
          file.path("d_qa_stack/out", d_qa_version_identifier, .)
      }
    )

  )

}
