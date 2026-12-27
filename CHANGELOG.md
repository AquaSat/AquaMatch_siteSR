# Changelog

All notable changes to this repository are documented in this file. Releases
are tagged by date (`vYYYY-MM-DD`) rather than semantic version, matching this
repo's [GitHub releases](https://github.com/AquaSat/AquaMatch_siteSR/releases).
The bookdown that documents this workflow is in the
[AquaMatch_lakeSR](https://github.com/AquaSat/AquaMatch_lakeSR) repository
(`bookdown/`); changes to it are noted below.

## [Unreleased]

### Added
- **Configuration checks and `qa_version` setting**
  (`config.yml`, `src/check_siteSR_config.R`, `src/check_version_reuse.R`,
  `src/check_download_only.R`, `run_targets.Rmd`): the new `qa_version`
  setting labels the QA'd .csv files, metadata exports, site information file,
  and their Drive folder and id file, rather than the GEE `run_date`, so the
  QA steps can be re-run (e.g. with different thresholds) without re-running
  GEE. `check_siteSR_config.R` replaces the checks in the `siteSR_config`
  target when the pipeline is defined. It checks that all on/off settings are
  TRUE or FALSE, that the version settings are dates,
  that the settings are not combined in a way that would pair new upstream data
  with published downstream data, and that the Drive id files exist for the
  versions that would be downloaded. It stops with an explanation if
  `update_and_share` (from the previous version of this pipeline) is included 
  in `config.yml`. `check_version_reuse.R` checks,
  for each group the configuration runs, whether its version label
  (`collated_site_version`, the GEE `run_date`, `qa_version`) is already in the
  Drive id files in this repository, lists any that are, and asks whether to
  continue; `tar_make()` in `run_targets.Rmd` only runs if none are reused or
  you answer yes. With `share_to_Drive: TRUE`, continuing overwrites the
  published files on Google Drive. `check_download_only.R` similarly asks
  whether to continue if every on/off setting is FALSE (the pipeline would only
  download the published files). It points to the AquaMatchr package, which
  provides them, as do the README, `run_targets.Rmd`, and `config.yml` for
  users who do not need to re-run the workflow.
- **Two additional AquaMatch parameters added**: sites from the AquaMatch
  colored dissolved organic matter (cDOM) and water color (WC) harmonization
  process (targets `a_AquaMatch_cdom_sites` and `a_AquaMatch_wc_sites`; Drive
  ids in `a_compile_sites/in/cdom_drive_ids.csv` and `wc_drive_ids.csv`) in
  addition to chlorophyll *a*, dissolved organic carbon, Secchi disc depth, and
  total suspended solids. 
- **NHD Best Resolution manifest and GeoPackage download** (targets
  `a_HUC4_manifest`, `a_save_HUC4_manifest`, `a_HUC4_gpkg`): lists every NHD
  Best Resolution HU4 GeoPackage on The National Map with its last-modified
  date and ETag, saves it as
  `a_compile_sites/out/siteSR_NHD_manifest_[collated_site_version].csv`, and
  downloads each HUC4's GeoPackage once before the branches that read it. A
  GeoPackage whose ETag differs from the manifest stops the run, so the NHD
  files are fixed for a version of the site list. The GeoPackages are removed
  once all sites have been attributed (`a_remove_NHD_gpkg`; when `run_GEE` is
  TRUE, after the site-grouping examples are made). The manifest is saved to
  Drive with the sites (targets `a_export_HUC4_manifest` and
  `a_HUC4_manifest_Drive_id`; ids in
  `a_compile_sites/out/HUC4_manifest_drive_id_v{collated_site_version}.csv`) and
  retrieved for `collated_site_version` when `compile_locations` is FALSE and
  `run_GEE` is TRUE (it is needed for the site-grouping examples); the
  configuration check stops if the manifest for that version is not in the id
  file.
- **Sites with overlapping buffers are grouped before Earth Engine extraction**
  to reduce redundant EECU use (new targets `c_site_crosswalk` and
  `c_extraction_sites`, using the new function `cluster_sites_for_GEE()`).
  After the remote sensing visibility check, RS-visible sites are grouped when
  (1) the buffers (`site_buffer`, 200 m) of every pair of sites in the group
  overlap by at least `overlap_threshold` percent of the buffer area (75%, or
  sites within ~79 m of each other) and (2) the sites are attributed to the
  same NHD waterbody (`wb_nhd_id`, Lake/Reservoir and Pond sites) or the same
  NHD flowline (`fl_nhd_id`, Stream and Ditch/Canal sites), regardless of
  `flag_wb`/`flag_fl`. Lake/Pond and Stream/Canal sites without an assigned
  feature are not grouped; Estuary and Other sites are grouped with sites of
  the same `harmonized_site_type`. Only one site per group, the "extraction
  site", is sent to GEE. The extraction site is a member of its group (so
  acquired data stay keyed to a real `siteSR_id`), chosen as the member with
  the best `flag_wb`/`flag_fl`, then the medoid, then the lowest `siteSR_id`.
  Groups are built greedily from a deterministic spatial ordering, so that the
  groups are reproducible, using {RANN} for the neighbor search.
- **Site-grouping examples for the AquaMatch bookdown in the lakeSR repository**
  (new targets `c_crosswalk_examples`, `c_export_crosswalk_examples`, and
  `c_crosswalk_examples_Drive_id`, only when `run_GEE` is TRUE). Selects
  example groups by rule from `c_site_crosswalk` and collects the NHD
  geometries for them, then exports the (small) result to Drive for the lakeSR
  workflow. 
- **One combined Earth Engine export per mission group and chunk** summarizes
  all configured DSWE variants (`DSWEcombo1-1a`, etc.), aligned with the lakeSR
  pull (`c_siteSR_script`). The combined files are split by DSWE variant during
  collation (see Changed).
- **Pull data are back-joined to all RS-visible sites** (targets
  `d_Landsat_feather_files` and the HUC2-sorted .csv targets, e.g.
  `d_Landsat4_collated_data`). Data are keyed to the extraction site for the EE
  pull, so rows are now duplicated for every visible site in its group in the
  final siteSR remote sensing data files. This is for consistency with our
  AquaMatchr package. `siteSR_id` remains the unique site id, and two new
  columns are added to the remote sensing data files: `extraction_siteSR_id`
  and `flag_grouped_extraction`, placed after `siteSR_id`. `d_unique_huc2` uses
  all RS-visible sites in `c_site_crosswalk` to define the HUC2s to process.
- **Extraction site crosswalk columns in the site information file**: the
  crosswalk created in `c_site_crosswalk` is added to the site information in
  `d_site_info` (written by `d_site_info_file`). It contains one row for every
  RS-visible `siteSR_id` with `extraction_siteSR_id`, `n_sites_in_cluster`,
  `cluster_basis` (waterbody, flowline, location_and_type, unclustered),
  `dist_to_extraction_site_m`, `flag_grouped_extraction`, and the NHD assignment
  and shoreline flags and distances at the extraction site
  (`extraction_flag_wb`, `extraction_flag_fl`, `extraction_dist_to_shore`,
  `extraction_dist_to_fl`, `extraction_flag_optical_shoreline`,
  `extraction_flag_thermal_TM/ETM/TIRS_shoreline`). The flags describe the area
  summarized in GEE, so the extraction site's flags apply to every site in the
  group.
- The QA step saves the record counts behind its summary figures
  (`d_qa_stack/qa/{mission_id}_{DSWE}_drop_summary.csv`: unfiltered records,
  and records after each filter) and the number of rows in each published
  feather file (`d_qa_stack/qa/{mission_id}_{DSWE}_published_rows.csv`,
  `sort_qa_Landsat_data()` with `file_type = "feather"`), so the bookdown
  captions can cite the counts instead of hard-coding them.

- **Path-row completeness check and re-run** (`c_pathrow_completeness`,
  `c_rerun_missing_pathrows`, `c_siteSR_contents_initial`,
  `c_siteSR_stack/src/check_pathrow_completeness.R`): after the Earth Engine
  tasks finish, the files on Drive are compared with the path-rows that were
  sent. Each path-row must have a metadata file and a site file for every chunk
  of 5,000 sites for both LS457 and LS89 (run against the v2026-10-29 folder, it
  finds the three missing chunks: LS457 015034 chunk 0, LS457 016041 chunk 1,
  LS89 027027 chunk 0). Missing files are written to
  `c_siteSR_stack/out/missing_pathrows_v{run_date}.csv`, re-sent to Earth
  Engine, and merged into the export folder. `c_siteSR_contents` (the file list
  used for collation) is now made after the re-run, and stops if any path-rows
  are still missing. Previously a failed task left no file on Drive and no
  error in {targets}.

- **Sites outside of a feasible area are flagged and not sent to Earth Engine**
  (`is_far_from_HUC8()`, `a_sites_add_HUC8`, `a_save_all_site_locs_local`): sites
  more than 100 km from every WBD HUC8 polygon, mostly due to coordinates that
  are wrong as reported (e.g. a missing minus sign on the longitude), have a new
  `flag_HUC8` value of 5. They remain in the site information file, but are left
  out of the visibility assessment and all later acquisition steps, so
  `flag_RS_visible` is always 0. These sites were previously flagged 3 or 4.

- **RS-visible sites without data are flagged** (`find_sites_without_data()`,
  target `d_site_data_flags`): the site information file has a new column,
  `flag_no_data` (0 = has data, 1 = no data returned from Earth Engine, 2 = data
  returned but no records passed QA, NA = not RS-visible).
  In v2026-12-22, 52,321 of 423,203 RS-visible sites are flagged 1 and 4,671
  are flagged 2. Sites flagged 1 are mostly ocean and coastal sites: the
  hillshade and hill shadow masks in the pull use the MERIT DEM, which has no
  values over the ocean, so all pixels at these sites are masked.

### Changed
- **Recommended R package versions are listed** (`run_targets.Rmd`): to help the
  pipeline run smoothly, the package installer now installs or updates packages
  that are missing or older than the versions we used (listed in the bookdown,
  ch. 03), rather than only checking that each package is installed. Newer
  versions are kept and noted, and differences do not stop the workflow. {crew}
  is listed as 1.3.3 because 1.3.1 stops workers in the middle of a task (e.g.
  `a_sites_add_HUC8`: "the crew worker of task ... crashed"); this was fixed in
  {crew} 1.3.2.
- **`siteSR_id` values differ from earlier releases.** Ids are assigned by row
  number when sites are compiled, so the ids in this release do not match those
  in previous versions.
- The Drive parent folder is set only once: `drive_project_folder` in
  `config.yml`. `proj_parent_folder` was removed from `gee_config.yml`, and the
  GEE export folders and the collated-raw folder checks use the general
  configuration setting instead of two settings that could disagree.
- The Drive project folder and its `targets/` subfolder are only created when
  the configuration needs them (`share_to_Drive`, or `run_pekel`/`run_GEE` for
  the parent folder). Download-only runs no longer create empty folders on the
  user's Drive.
- `run_targets.Rmd` has a Google Drive authentication step (`drive_auth()`)
  before the pipeline runs, which is a mirror to the lakeSR run_targets.Rmd.
- `collate_metadata_from_drive()` stops, naming the file, if a metadata file
  cannot be read, instead of silently skipping it (QA would otherwise drop all
  data from the scenes in that file).
- `run_targets.Rmd` package installer now includes `tigris`, `RANN`, `googledrive`,
  `data.table`, `dataRetrieval`, `curl`, `viridis`, and `stringi`.
- `python/pySetup.R` rewritten (from lakeSR) so a missing or empty `env/` is
  actually (re)built; Python 3.12 with pinned `earthengine-api`, `pandas`,
  `numpy`, `pyyaml` versions; dropped the unused `pyreadr`.
- **`update_and_share` is replaced by `run_QA` and `share_to_Drive`**
  (`config.yml`, all groups): running the QA steps locally no longer requires
  sending files to Google Drive. `run_QA` runs the -d- QA steps locally (or, if
  FALSE, downloads the published siteSR files for `qa_version`; `run_GEE`
  requires `run_QA`), and `share_to_Drive` sends the outputs of the groups that
  run to Drive and saves their Drive ids (sites in -a-, GEE configuration and
  visible sites in -b-, crosswalk, crosswalk examples and collated files in -c-,
  siteSR files in -d-). In -d-, the HUC2-sorted .csv files (made in
  `d_qa_stack/export/`) are only made when `share_to_Drive` is TRUE and are no
  longer uploaded to Drive; only the final siteSR feather files, scene-level
  metadata exports, and site information file are uploaded, with their Drive
  ids saved in
  `d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v[qa_version].csv`.
  Previously, the -a-, -b-, and -c- groups always uploaded to Drive when they
  ran. The site information file (`d_site_info_file`) is now written whenever
  `run_QA` is TRUE. With `run_GEE: FALSE`, the collated files are only
  downloaded if `run_QA` is TRUE.
- **Every Drive id file is labeled with the version of the group that made
  it** (targets `a_all_site_locs_Drive_id`, `a_sites_with_NHD_Drive_id`,
  `a_HUC4_manifest_Drive_id`, `b_yml_Drive_id`, `b_visible_site_Drive_id`,
  `c_site_crosswalk_Drive_id`, and `c_crosswalk_examples_Drive_id`;
  `src/check_siteSR_config.R`, `.gitignore`): the id files for single targets
  are now `a_compile_sites/out/{all_site_locations, sites_with_NHD,
  HUC4_manifest}_drive_id_v{collated_site_version}.csv`,
  `b_determine_RS_visibility/out/{gee_yml_id, visible_site_id}_v{run_date}.csv`,
  and `c_siteSR_stack/out/{site_crosswalk, crosswalk_examples}_drive_id_v{run_date}.csv`
  (read with `pekel_gee_version`), and each lists only that version. Previously
  each file was rewritten with whatever versions were in the Drive `targets/`
  folder, so the ids for earlier versions were lost when a new Drive project
  folder was used. The configuration check stops if the id file for a
  downloaded target and version does not exist or does not list it. The
  existing files were renamed for their versions (2026-10-26 and 2026-10-29).
- **NHD waterbody and flowline assignment uses NHD Best Resolution for all
  HUC4s** (targets `a_sites_by_HUC4`, `a_add_NHD_waterbody_info`, and
  `a_add_NHD_flowline_info`). Previously, NHDPlusV2 was used for CONUS and NHD
  Best Resolution outside of CONUS. The switch was made because the
  {hydrogeofetch} (previously {nhdplusTools}; renamed in `a_compile_sites.R` and
  `run_targets.Rmd`) `get_huc()`, `get_waterbodies()`, and `get_nhdplus()`
  (flowlines) calls used to fetch NHDPlusV2 features repeatedly timed out.
  Sites are regrouped by HUC4 with only the columns needed for NHD assignment
  (`a_sites_by_HUC4`), and branches are now one per HUC4 instead of every HUC4
  crossed with every source/site type group (which loaded up to ~700k sites per
  branch and exhausted memory when branches ran in parallel). Both NHD targets
  run in the main R process (`deployment = "main"`) rather than on {crew}
  workers; the flowline layer is read with a filtered query; and intersections,
  nearest feature, distances, and buffers are calculated in a local UTM zone
  using planar geometry (faster and lighter than s2 for large NHD layers; the
  distance to the paired feature is processed once per feature). Because all
  sites now use the same source, the `wb_nhd_source` and `fl_nhd_source`
  columns were removed. Flag definitions are unchanged.
- **Ditch/Canal sites are treated like River/Stream sites for flowline
  assignment** (`a_add_NHD_flowline_info`): flowline info is removed
  (`flag_fl` = 3) when the nearest flowline is > 500 m away.
- HUC8 assignment (`a_sites_add_HUC8`) intersects only the site point
  geometries with the WBD HUC8 polygons in planar geometry and keeps the first
  HUC8 for sites on a boundary, rather than joining the full site table to the
  national polygons (which used several GB per branch and crashed {crew}
  workers). The files of sites unable to be assigned a HUC8 are now named by
  source and harmonized site type
  (`a_compile_sites/out/failed_HUC/[source]_[site type]_sites_unable_to_assign_HUC08.csv`).
- **Earth Engine pull settings** (`c_siteSR_script`): locations are sorted
  spatially before chunking, the hillshadow neighborhood is 100 pixels, the
  LS89 aerosol band (Band 1) is no longer used to screen pixels for unrealistic
  values, and scene-level cloud filtering follows the `cloud_filter` config
  setting.
- **The GEE task wait only counts this run's tasks**
  (`c_siteSR_tasks_complete`): previously it counted any queued or running task
  among the 20 most recent tasks in the EE project, so tasks from other
  pipelines (e.g. lakeSR) could hold up the siteSR pipeline. It now counts
  tasks whose description starts with `{proj}_` and ends with `_v{run_date}`, as
  in the Pekel wait (`b_pekel_tasks_complete`) and in lakeSR.
- **The raw GEE files are downloaded, split, and collated one at a time**
  (targets `c_make_collated_metadata` and `c_make_collated_point_files`,
  ported from lakeSR): the `c_data_segments`, `c_download_files`, and
  `c_split_combined_files` targets are replaced by
  `collate_metadata_from_drive()` (`c_make_collated_metadata`, one branch per
  mission group) and `collate_sites_from_drive()`
  (`c_make_collated_point_files`, one branch per mission group and first two
  digits of the WRS path, collating all DSWE variants from one read of each
  file). Each raw file is downloaded, its rows are added to the collated
  files, and it is deleted, so the raw files (~260 GB for v2026-10-29) and the
  per-variant split files are never all on disk. Raw files already downloaded
  completely to `c_siteSR_stack/down/{run_date}/{LS457, LS89, metadata}/` by
  earlier versions of this workflow are read in place and kept. Site files are
  read ~64 MB at a time. `c_WRS_prefix` now comes from the names of the
  exported files, and `c_collated_siteSR_files` lists the files returned by
  the collation targets. Checked against the v2026-10-29 collated files for
  LS89 WRS paths 000-009 (Landsat 8 and 9, DSWE1 and DSWE1a) and the LS89
  metadata: identical rows, columns, types, and values.
- **The intermediary collated files are Parquet files** (targets
  `c_make_collated_metadata`, `c_make_collated_point_files`, and the -d-
  targets that read them): zstd-compressed Parquet files in row groups of
  500,000 rows (~15% smaller than the lz4-compressed feather files in the test
  above), with identical data.
- **QA'd data are streamed into one QA'd file per mission and DSWE type, and
  streamed into the sorted .csv files** (targets `d_qa_Landsat_files`,
  `d_Landsat_feather_files`, and the HUC2-sorted .csv targets, ported from
  lakeSR): `qa_and_document_LS()` reads the collated files a chunk of rows at a
  time and writes
  `d_qa_stack/qa/siteSR_QA_{mission}_{DSWE}_v{qa_version}.feather` (previously
  one QA'd file per collated file), and `sort_qa_Landsat_data()` back-joins
  each chunk to the visible sites and appends it to the .csv, filtering to the
  extraction sites of the HUC2 in Arrow before the data are loaded into R.
  Memory use no longer grows with the size of a mission. `d_qa_files_list` is
  no longer used. Checked against the published Landsat 4 DSWE1 file: same
  rows and columns, and the HUC2 files together equal the whole file. Row
  order within the .csv files differs from earlier versions (rows are ordered
  by `siteSR_id` within each chunk of the QA'd file).
- **`prop_clouds` and `prop_hillShadow` are rounded to 4 decimals,
  `mean_hillShade` to 2 decimals, and `pCount_*` and `flag_*` columns are
  stored as integers** (`d_qa_Landsat_files`): proportions describe at most
  ~50 pixels, so 4 decimals keeps every distinct value; `mean_hillShade` is a
  mean of integer hillshade values (0-255) over the same pixels. Proportions
  were previously unrounded, and `mean_hillShade` was rounded with the optical
  data (3 or 4 decimals).
- **Updated diagnostic column retention** (`d_Landsat_feather_files` and the
  HUC2-sorted .csv targets). The `pCount_*` mask diagnostic columns ending in
  `val`, `glint`, `thresh`, `zero`, `opac`, and `aero` were previously dropped
  from the HUC2 `.csv` files because they did not tally correctly ([#39](https://github.com/AquaSat/AquaMatch_siteSR/issues/39), [#40](https://github.com/AquaSat/AquaMatch_siteSR/issues/40));
  the tallies are fixed (see Fixed), so these columns are now retained,
  including `pCount_ir_glint`. It is 0 for DSWE1 and DSWE3 by construction
  (the DSWE water tests conflict with its criteria) and is non-zero only rarely
  for DSWE1a: in v2026-10-29 it was non-zero in 40 of ~127 million DSWE1a
  records (Landsat 5, at most 3 pixels). `.csv` and `.feather` files in `d_qa_stack/export` and `d_qa_stack/out` have more
  columns than in v2025-06-06 and are larger.
- **Feather files are read and written with `read_ipc_file()` and
  `write_ipc_file()`** (the -d- QA targets and the Drive helpers
  `export_single_target()` and `retrieve_target()`): `read_feather()` is
  deprecated and `write_feather()` superseded in {arrow} (warnings as of
  26.0.1). 

### Fixed
- **Several Drive folders with the same name were made for one GEE run** (new
  function `make_gee_export_folder()`, targets `b_make_pekel_folder` and
  `c_make_siteSR_folder`): Earth Engine makes the export folder if it does not
  exist, and the first tasks to finish could each make one (the stopped
  2026-12-21 run made three). The folder is now made once, in
  `drive_project_folder`, before any tasks are sent, and Earth Engine writes to it,
  so the steps that moved the folder after the exports were removed
  (`b_move_pekel_folder`, `c_move_siteSR_folder`, `move_gee_folder_to_parent()`).
- **A failed WQP or NWIS site request silently dropped a whole state**
  (`get_site_info()`, targets `a_WQP_site_metadata` and `a_NWIS_site_metadata`):
  requests were wrapped in `safely()` and errors were discarded, so during an NWIS
  outage on 2026-12-21 the site list was made without the NWIS sites for Alabama,
  Florida, Georgia, and the District of Columbia. A failed request is now tried
  up to 4 times, and the pipeline stops, naming the state, if it still fails.
- Sites in the Northern Mariana Islands are now included: {dataRetrieval} does not
  recognize the code description from the WQP, so both requests always failed (and
  were discarded). They are now requested by code (`US:69` and `MP`).
- **Site list (-a- group):** empty-string `HUCEightDigitCode` values from the
  WQP are set to `NA` (so they are flagged 1/4 rather than 2), and `flag_HUC8`
  of 3 applies to any site type with a reported HUC8 that could not be assigned
  (previously only estuaries). This replaces the post-hoc patch
  (`d_site_info_patch.Rmd`, removed), which only changed the final site
  information file.
- `harmonize_crs()` no longer drops sites with a missing datum (`split()` on
  the datum name discarded the `NA` group); sites are split by EPSG code, and
  the fallback that replaced unmatched EPSG codes with 4326 now assigns them.
- NWIS sites with a missing coordinate are filtered correctly
  (`!is.na("dec_long_va")` tested a string, not the column).
- A failed NHD waterbody or flowline lookup for a HUC4 is no longer reported as
  "no HUC8 assignment": the sites are returned with `flag_wb` = 5 or `flag_fl`
  = 6, and the HUC4 is logged (with the error message) in
  `a_compile_sites/mid/huc4_wbd_no_process.txt` / `huc4_fl_no_process.txt`.
- `config.yml`: the `default` `pekel_gee_version` is 2026-10-29 (was
  2025-10-29, which does not match any published version).
- The Drive id files for the crosswalk
  (`c_siteSR_stack/out/site_crosswalk_drive_id_v{run_date}.csv`), the crosswalk
  examples (`crosswalk_examples_drive_id_v{run_date}.csv`), and the siteSR
  files (`d_qa_stack/out/siteSR_Landsat_QA_feather_files_drive_ids_v*.csv`) are
  tracked in the repository (they were ignored by `.gitignore`, so the
  `default` configuration could not retrieve the crosswalk).
- Sites from the WQP without a latitude or longitude are dropped before the CRS
  harmonization (`a_harmonized_WQP_sites`).
- **Unclosed double quotes in the site list failed EDI requirements** ([#45](https://github.com/AquaSat/AquaMatch_siteSR/issues/45)):
  `clean_text_fields()` now removes double quotes and control characters from
  `org_id`, `loc_id`, and `MonitoringLocationTypeName` when sites are collated
  (`a_all_site_locations`; sites that become duplicates after this cleaning are
  dropped) and from all character columns of `a_sites_with_NHD_info` before the
  site file is written. Previously, a patch (`a_all_site_locations_patch.Rmd`)
  was applied to the written file.
- **Re-running the Pekel step without re-compiling locations failed**
  (`compile_locations: FALSE`, `run_pekel: TRUE`): `b_pekel_locs` depended on
  `a_save_all_site_locs_local`, and read the
  `a_compile_sites/out/a_all_site_locations.csv` file it writes, which only
  existed when the sites were compiled. `a_save_all_site_locs_local` now
  writes this file from the retrieved sites.
- **Re-running GEE without re-running the Pekel step used the published GEE
  settings** (`run_pekel: FALSE`, `run_GEE: TRUE`): `b_yml` was the published
  GEE configuration for `pekel_gee_version` rather than `gee_config.yml`, so
  changes to the GEE settings (and the new `run_date`) were not used, and
  `b_determine_RS_visibility/run/yml.csv`, which the GEE scripts read, was not
  written. `b_yml` is now made from `gee_config.yml` in this configuration,
  with the published visible sites for `pekel_gee_version`; with
  `share_to_Drive: TRUE`, both are saved to Drive under the new `run_date`
  (new target `b_visible_site_Drive_id_update`) so they can be retrieved when
  `run_GEE` is FALSE. When `run_pekel` is FALSE, the configuration check
  (`src/check_siteSR_config.R`) now stops if the visible sites (and, when
  `run_GEE` is also FALSE, the GEE settings) for `pekel_gee_version` are not
  listed in the Drive id files in `b_determine_RS_visibility/out/`.
- **Interrupted Drive downloads left empty or partial files that were never
  re-downloaded** (targets `b_pekel_download`, `c_make_collated_metadata`,
  `c_make_collated_point_files`, `c_download_siteSR_files`, and
  `d_retrieve_siteSR_files`; new helper `download_drive_file()`): files were
  downloaded with `try(drive_download(..., overwrite = FALSE))`, so a download
  that was interrupted left a partial file that every later run skipped
  (lakeSR found 41 such files in its v2026-10-29 download). Files are now
  downloaded to a temporary name and renamed when they match their size on
  Drive, are retried up to 3 times, and the target stops if a file still does
  not match; complete local copies are not downloaded again. When Drive has
  more than one file with the same name, the most recent is used, and files
  that are empty on Drive are skipped with a warning. This applies to the
  Pekel downloads, the raw GEE files, and downloads of published files. None
  of the local v2026-10-29 raw GEE (2,779) or Pekel (768) downloads were empty
  or truncated.
- **UTM EPSG code was wrong for Alaska and Hawaii** in `c_siteSR_locs_filtered`:
  the code was built as `paste0("EPSG:326", zone)`, so UTM zones 1-9 were
  projected to EPSG:3261-3269, which are not UTM zones, and the site buffer was
  drawn in the wrong CRS when checking containment in the path-row. It is now
  `32600 + zone` (`32700 + zone` in the southern hemisphere).
- **Landsat 8/9 aerosol mask was inverted** ([#47](https://github.com/AquaSat/AquaMatch_siteSR/issues/47), [lakeSR #66](https://github.com/AquaSat/AquaMatch_lakeSR/issues/66); `c_siteSR_script`):
  `add_sr_aero_mask` returns 1 for climatology/low aerosol, but the Landsat 8/9
  pull took `.eq(0)` of it, so medium/high-aerosol pixels were *kept* and
  climatology/low-aerosol pixels were masked. The pull now takes `.eq(1)`, so
  medium/high-aerosol pixels are masked as documented. `pCount_high_aero` was
  inverted in the same way and now counts medium/high-aerosol pixels. All
  Landsat 8/9 summaries in previous releases (e.g. v2025-06-06) are affected;
  Landsat 4, 5, and 7 (atmospheric opacity mask) are not. Comparing the
  2025-06-06 and 2026-10-29 runs at the same locations (DSWE1, scenes through
  2024-12-30), Landsat 5/7 records are 98.5% common to both runs with identical
  band values, while only ~30% of Landsat 8/9 site-scene records are common,
  mean `prop_clouds` falls from ~0.065 to ~0.017, and the share of records
  with a negative median Aerosol band falls from ~8.5% to ~0.9%. This is the
  same fix as in AquaMatch_lakeSR.
- **`prop_hillShadow` was inverted** (`c_siteSR_script`): it was the mean of the
  `ee.Terrain.hillShadow` band (1 = illuminated), so it reported the
  proportion of the buffer that was *illuminated*, not shaded as documented. The
  band is now inverted before the reduction. Values in previous releases equal 1
  minus the documented value. This is a diagnostic tally only; masking of
  summarized pixels was not affected.
- **`pCount_unreal_val` and `pCount_sun_glint` were always 0**
  ([#39](https://github.com/AquaSat/AquaMatch_siteSR/issues/39), [#40](https://github.com/AquaSat/AquaMatch_siteSR/issues/40); `c_siteSR_script`): they were tallied after the pixels they count had
  already been masked, so were 0 in every record of the 2025-06-06 data. The
  `pCount_*` diagnostic tallies (`high_aero`/`high_opac`, `unreal_val`,
  `sun_glint`, `ir_glint`, and the per-band `*_zero`, `*_thresh`, `*_glint`,
  and `*_ir_glint` columns) are now restricted to the DSWE water area for each
  variant after the hillshadow, cloud, and opacity/aerosol masks.
- **Exported metadata was not filtered for image quality**
  (`d_Landsat_metadata_formatted`): the filter `data[image_qual_name >= 8]`
  compared the column name (text) to 8 and its result was not saved, so scenes
  with image quality < 8 were included in the `siteSR_collated_metadata_*.csv`
  exports. Those scenes are now dropped (11,788 of 361,255 LS457 scenes and 45
  of 172,374 LS89 scenes for v2026-10-29); site data were already filtered for
  image quality in the QA step.
- **Optical data rounding now follows radiometric resolution and is applied
  before the NIR/SWIR filter** (`d_qa_Landsat_files`): optical data are rounded
  to 3 decimals for Landsat 4/5/7, 4 decimals for Landsat 8, and 5 decimals for
  Landsat 9 (previously 3 decimals for all missions, which produced exact 0 Nir
  values for ~2-3% of Landsat 8/9 records and broke ratio-based band math).
  Thermal data remain at 2 decimals for all missions. Rounding now happens
  before the NIR/SWIR filter, so the filter is applied to published values.
  Landsat 8/9 optical values differ at the fourth decimal from previous
  releases, and Landsat 9 values carry a fifth decimal. See the AquaMatch_lakeSR
  bookdown (`04-Landsat_C2_SRST.Rmd`, `06-post_hoc_qa.Rmd`) for details and
  caveats.

## [v2026-01-28] - 2026-01-28
Patched a single unclosed double quote in the `loc_id` column of the collated
site list (`a_all_site_locations_patch.Rmd`, [#45](https://github.com/AquaSat/AquaMatch_siteSR/issues/45)) and added the
2026-01-28 version of the file; the {targets} were unchanged.

## [v2026-01-16] - 2026-01-16
Revised the data usage and quality standards disclaimer.

[Unreleased]: https://github.com/AquaSat/AquaMatch_siteSR/compare/v2026-01-28...HEAD
[v2026-01-28]: https://github.com/AquaSat/AquaMatch_siteSR/releases/tag/v2026-01-28
[v2026-01-16]: https://github.com/AquaSat/AquaMatch_siteSR/releases/tag/v2026-01-16
