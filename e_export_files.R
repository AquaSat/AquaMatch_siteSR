# Targets list to export the final siteSR files (and share them on Drive)

# Define {targets} workflow -----------------------------------------------

# If the QA steps are run locally (`run_QA`), the site information file is
# written alongside the QA'd .csv files from the -d- group, and in admin
# updates (`share_to_Drive`) all of these files are sent to Drive, with their
# Drive ids saved in `e_export_files/out/`. If `run_QA` is FALSE, the published
# files (including the site information file) are downloaded in the -d- group.

if (config::get(config = general_config)$run_QA) {

  # target objects in workflow
  e_export_files <- list(

    # make the directories for the files created in this group
    tar_target(
      name = e_check_dir_structure,
      command = {
        directories = c("e_export_files/",
                        "e_export_files/out/",
                        "e_export_files/export/")
        walk(directories, function(dir) {
          if(!dir.exists(dir)){
            dir.create(dir)
          }
        })
      },
      packages = "tidyverse"
    ),

    # site information for all sites compiled upstream, with a flag for whether
    # the site is RS-visible, and the grouping/extraction site information for the
    # visible sites. This is the companion to the pull data, which are not
    # annotated with site-level information.
    tar_target(
      name = e_site_info,
      command = {
        a_sites_with_NHD_info %>%
          mutate(huc2 = str_sub(assigned_HUC, 1, 2),
                 flag_RS_visible = as.integer(siteSR_id %in% c_site_crosswalk$siteSR_id)) %>%
          left_join(c_site_crosswalk, by = "siteSR_id") %>%
          mutate(flag_grouped_extraction = as.integer(n_sites_in_cluster > 1)) %>%
          relocate(siteSR_id, flag_RS_visible, huc2)
      },
      packages = "tidyverse"
    ),

    tar_target(
      name = e_site_info_file,
      command = {
        e_check_dir_structure
        fp <- file.path("e_export_files/export/",
                        paste0("siteSR_site_information_v", d_qa_version_identifier, ".csv"))
        write_csv(e_site_info, fp)
        fp
      },
      format = "file",
      packages = "tidyverse"
    )

  )

  # Admin updates only: send the siteSR files to Drive ----------------------

  if (config::get(config = general_config)$share_to_Drive) {

    e_export_files <- c(e_export_files, list(

      # make a list of the sorted files, metadata exports and site information
      tar_files(
        name = e_all_sorted_Landsat_files,
        command = as.vector(c(d_Landsat4_collated_data, d_collated_Landsat5_by_huc2,
                              d_collated_Landsat7_by_huc2, d_collated_Landsat8_by_huc2,
                              d_Landsat9_collated_data, d_Landsat_metadata_formatted,
                              e_site_info_file))
      ),

      tar_target(
        name = e_check_Drive_siteSR_folder,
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

      tar_target(
        name = e_send_siteSR_files_to_drive,
        command = export_single_file(file_path = e_all_sorted_Landsat_files,
                                     drive_path = e_check_Drive_siteSR_folder,
                                     google_email = siteSR_config$google_email),
        packages = c("tidyverse", "googledrive"),
        pattern = map(e_all_sorted_Landsat_files),
        cue = tar_cue("always")
      ),

      tar_target(
        name = e_save_siteSR_drive_info,
        command = {
          e_check_dir_structure
          drive_ids <- e_send_siteSR_files_to_drive %>%
            select(name, id)
          write_csv(drive_ids,
                    paste0("e_export_files/out/siteSR_qa_files_drive_ids_v",
                           d_qa_version_identifier,
                           ".csv"))
          drive_ids
        },
        packages = c("tidyverse", "googledrive"),
        cue = tar_cue("always")
      ),

      # the final siteSR feather files (one per mission and DSWE type) go to the
      # same Drive folder, with their Drive ids in a separate file so that
      # `run_QA: FALSE` downloads only the .csv files listed above
      tar_files(
        name = e_Landsat_feather_files,
        command = as.vector(d_Landsat_feather_files)
      ),

      tar_target(
        name = e_send_feather_files_to_Drive,
        command = export_single_file(file_path = e_Landsat_feather_files,
                                     drive_path = e_check_Drive_siteSR_folder,
                                     google_email = siteSR_config$google_email),
        packages = c("tidyverse", "googledrive"),
        pattern = map(e_Landsat_feather_files),
        cue = tar_cue("always")
      ),

      tar_target(
        name = e_save_feather_drive_info,
        command = {
          e_check_dir_structure
          drive_ids <- e_send_feather_files_to_Drive %>%
            select(name, id)
          write_csv(drive_ids,
                    paste0("e_export_files/out/siteSR_Landsat_QA_feather_files_drive_ids_v",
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

  e_export_files <- list()

}
