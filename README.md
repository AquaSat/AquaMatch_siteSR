# AquaMatch_siteSR

This repository determines remote sensing visibility and acquires surface reflectance data for RS-visible sites from the Water Quality Portal harmonized datasets and National Water Information System site locations and is part of the AquaMatch repository constellation.

If you do not need to re-run any portion of this workflow, please refer to the [AquaMatchr](https://github.com/AquaSat/AquaMatchr) package for streamlined access to the published siteSR files and the rest of the AquaMatch data products.

Documentation of the AquaMatch workflow, including how siteSR fits in, is available in the [AquaMatch_lakeSR bookdown](https://aquasat.github.io/AquaMatch_lakeSR/index.html).

We suggest users use the `run_targets.Rmd` script to run this workflow, as it walks through all necessary configuration and authentication steps prior to running the workflow.

This repository is covered by the MIT use license. We request that all downstream uses of this work be available to the public when possible.

NOTE: there is a patch (`d_site_info_patch.Rmd`) that converts empty-string `HUCEightDigitCode` values (returned by the WQP when no HUC8 is reported) to `NA` in the final site information file (`d_qa_stack/out/siteSR_site_information_v[qa_version].csv`), and recalculates `flag_HUC8` so that a value of `3` applies to sites of any type, not only estuaries. It was run after the pipeline was completed, does not re-order rows or change `siteSR_id`, and writes a `_patched.csv` file next to the original. It only patches the site information file: `a_all_site_locations` and `a_sites_with_NHD_info` (and the locations .csv made from them) still contain the empty strings and the old `flag_HUC8` logic. It is a patch rather than a pipeline change to avoid invalidating the Earth Engine pull (`c_run_siteSR`). A fresh run of the pipeline will not include the fix until it is built into `a_compile_sites` (see issue #49). It was not implemented in this release because the Earth Engine pull had already been run when this issue was discovered.

## Prerequisites

Proper configuration of the general configuration file (`config.yml`) is necessary for proper pipeline function. This repository is stored in the 'default' configuration which loads the existing station list, default remote sensing visibility, and GEE run, and runs the QA steps locally (set `qa_version` to a new date for your QA'd files before running). These settings can be altered in the `config.yml` file to re-run or alter any portion of the pipeline:

-   `compile_locations`, `run_pekel`, `run_GEE`: re-run the -a-, -b-, and -c- groups (otherwise, the published files for `collated_site_version` and `pekel_gee_version` are downloaded). Re-compiling locations requires re-running the Pekel visibility step, which requires re-running GEE. To re-run only GEE (`run_pekel: FALSE`, `run_GEE: TRUE`), the published visible sites for `pekel_gee_version` are used with the GEE settings (including `run_date`) in `gee_config.yml`.
-   `run_QA`: run the -d- QA steps locally (required if `run_GEE` is TRUE). If FALSE, the published siteSR files for `qa_version` are downloaded (if that is all you need, the [AquaMatchr](https://github.com/AquaSat/AquaMatchr) package provides them).
-   `share_to_Drive`: send the outputs of the groups that run to Google Drive and save their Drive ids in this repository. This is intended for admin updates (ROSSyndicate) only; re-running any part of the pipeline does not require it.

The settings are checked when the pipeline is defined (`src/check_siteSR_config.R`), and `run_targets.Rmd` checks whether a configuration would only download published files or would write files under a version label that is already published before running the pipeline.

We also use a configuration file (`gee_config.yml`) for the GEE run. If you are external to the ROSS team, you will need to update some entries in this configuration file and update the general_config argument in the \_targets.R script in order to successfully run the Pekel and Landsat portions of this workflow (targets groups b & c). If using the "default" setting for the general configuration file, the GEE configuration file can be ignored.

## Targets Architecture

This repository uses multicore processing wherever possible. All quoted processing times below are based on the use of 11 cores on an MacBook Pro M2 with 64GB memory.

**\_targets.R:**

This initial group of targets checks the configuration settings in config.yml and checks for Google Drive folder architecture.

**a_compile_sites:**

This {targets} group collates all sites in the US and Territories that are stored in WQP and NWIS, creating a list of locations for which to acquire remote sensing data. All locations are associated with a HUC8 if one is not listed in the metadata for the site from the WQP, then the unique HUC4s are used to associate points with waterbodies and flowlines of the NHD Best Resolution files (for all HUC4s). Text fields are cleaned in this group (`clean_text_fields()`). Note that the empty-string `HUCEightDigitCode` values returned by the WQP are not converted to `NA` in this group, and `flag_HUC8` of `3` applies only to estuaries here; both are corrected in the final site information file by the patch described at the top of this file (`d_site_info_patch.Rmd`), until the fix is built into this group at the next re-run (see issue #49). Stream, river, canal and ditch sites more than 500 m from a flowline have their flowline information removed (`flag_fl` = 3). This step will take about one day to run, depending on the number of cores available for processing. If the general configuration setting `compile_locations` is set to FALSE, this step will acquire the previously-collated sites from Google Drive for the version date listed in the setting `collated_site_version` and processing time should be very quick.

**b_determine_RS_visibility:**

The resulting list of in situ locations from `a_compile_sites` are used to assess remote-sensing visibility in this {targets} group. Sites are assessed for visibility using the JRC Global Surface Water [@pekel2016] which is based on the historical Landsat record. This {targets} group takes a number of hours to run, if the general configuration of `run_pekel` is set to TRUE. If the configuration is set to FALSE, run time will be dependent on your internet connection (to access the previously-created files) and the number of cores available to run the workflow.

**c_siteSR_stack:**

This group of {targets} acquires Landsat Collection 2 SRST stacks for sites determined to be visible in the targets group `b_determine_RS_visibility` and the resulting acquisition files are collated in this step. If the configuration `run_GEE` is set to TRUE, run time depends mostly on the Earth Engine compute (EECU) quota of the Google Cloud project used for the pull: the v2026-10-29 GEE run (688 path-rows) took about four days to complete. If the configuration is set to FALSE, run time will be dependent on your internet connection (to access the previously-created files) and the number of cores available to run the workflow; the collated files are only downloaded if `run_QA` is TRUE.

The raw GEE export files (\~260 GB for v2026-10-29) are downloaded one at a time, checked against their size on Drive, added to the collated files, and deleted, so they are never all on disk at once. The collated files are zstd-compressed Parquet files (one per mission, first two digits of the WRS path, and DSWE type, plus one metadata file per mission group). (Collated files from earlier versions of this workflow were feather files, which the QA steps can still read.) The final QA'd siteSR files are feather files.

To reduce redundant Earth Engine compute, RS-visible sites are grouped before acquisition (target `c_site_crosswalk`, function `cluster_sites_for_GEE()`), and only one site per group, the "extraction site", is sent to Earth Engine. Sites are grouped when the buffers of every pair of sites in the group overlap by at least `overlap_threshold` (75% in `admin_update`) of the buffer area and the sites are attributed to the same NHD waterbody (Lake/Reservoir and Pond sites) or the same NHD flowline (Stream and Ditch/Canal sites); Estuary and Other sites are grouped with sites of the same site type, and Lake/Pond or Stream/Canal sites without an NHD assignment are not grouped. The extraction site is an actual site in the group, so the acquired data are keyed to its `siteSR_id`. The site information file (`siteSR_site_information_v[date].csv`) maps every RS-visible `siteSR_id` to its `extraction_siteSR_id` and provides the shoreline and NHD assignment flags at the extraction site (`extraction_*`), which describe the area summarized in Earth Engine and apply to every site in the group. These steps are only run if `run_GEE` is TRUE.

**d_qa_stack:**

Collated Landsat data are filtered for quality based on broadly applicable thresholds and streamed into one QA'd file per mission and DSWE type (`d_qa_stack/qa/`), so memory use does not grow with the size of a mission. QA'd SR data are exported as the final siteSR feather files (one per mission and DSWE type, `siteSR_{mission}_{DSWE}_[qa_version].feather`) to `d_qa_stack/out/`, along with scene-level metadata exports, all labeled with `qa_version`. A site information file (`siteSR_site_information_v[qa_version].csv`) is also written to `d_qa_stack/out/`: it includes a flag for RS visibility, the huc2 assignment, and the grouping and extraction site information (the extraction site crosswalk). If `share_to_Drive` is TRUE (admin updates), the data are also sorted into .csv files by HUC2 for Landsat 5, 7 and 8 (single files for Landsat 4 and 9) in `d_qa_stack/export/`; these are not made otherwise and are not uploaded to Drive. If `share_to_Drive` is TRUE, the feather files, metadata exports and site information file are uploaded to Drive, and their Drive ids are saved in `d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v[qa_version].csv` (they are not downloaded when `run_QA` is FALSE). If `run_QA` is FALSE, the published files for `qa_version` are downloaded instead. Data are keyed to the extraction site, so they are back-joined to every RS-visible site in the group: `siteSR_id` is the visible site, `extraction_siteSR_id` is the site sent to Earth Engine, and `flag_grouped_extraction` is 1 when more than one site was in the group.

## Note

Landsat remote sensing images used in analyses courtesy of the United States Geological Survey. Any use of trade, firm, or product names is for descriptive purposes only and does not imply endorsement by the U.S. Government.

## Disclaimer

Unless otherwise stated, all data, metadata and related materials are considered to satisfy the quality standards relative to the purpose for which the data were collected. Although these data and associated metadata have been reviewed for accuracy and completeness and approved for release by the U.S. Geological Survey (USGS), no warranty expressed or implied is made regarding the display or utility of the data for other purposes, nor on all computer systems, nor shall the act of distribution constitute any such warranty.
