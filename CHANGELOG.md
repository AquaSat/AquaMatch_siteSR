# Changelog

All notable changes to this repository are documented in this file. Releases
are tagged by date (`vYYYY-MM-DD`) rather than semantic version, matching this
repo's [GitHub releases](https://github.com/AquaSat/AquaMatch_siteSR/releases).
The bookdown that documents this workflow is in the
[AquaMatch_lakeSR](https://github.com/AquaSat/AquaMatch_lakeSR) repository
(`bookdown/`); changes to it are noted below.

## [Unreleased]

### Added
- **Check for reuse of published version labels before running the
  pipeline** (`src/check_version_reuse.R`, `run_targets.Rmd`): for each group
  the configuration runs, checks whether its version label
  (`collated_site_version`, the GEE `run_date`, `qa_version`) is already in
  the Drive id files in this repository, lists any that are, and asks whether
  to continue; `tar_make()` in `run_targets.Rmd` only runs if none are reused
  or you answer yes. With `share_to_Drive: TRUE`, continuing overwrites the
  published files on Google Drive. `src/check_download_only.R` similarly asks
  whether to continue if every on/off setting is FALSE (the pipeline would
  only download the published files), and points to the AquaMatchr package,
  which provides them. The README, `run_targets.Rmd`, and `config.yml` also
  point to AquaMatchr for users who do not need to re-run the workflow.
- **Configuration checks when the pipeline is defined**
  (`src/check_siteSR_config.R`): replaces the checks in the `siteSR_config`
  target. Checks that all on/off settings are TRUE or FALSE, that the version
  settings are dates, that the settings are not combined in a way that would
  pair new upstream data with published downstream data, and that the Drive id
  files exist for the versions that would be downloaded. Stops with an
  explanation if `update_and_share` is still in `config.yml`.
- **`qa_version` configuration setting**: the QA'd .csv files, metadata
  exports, site information file, and their Drive folder and id file are
  labeled with `qa_version` rather than the GEE `run_date`, so the QA steps can
  be re-run (e.g. with different thresholds) without re-running GEE. For this
  release, `qa_version` is 2026-10-29, so file names are unchanged.
- **Two additional AquaMatch parameters added**: sites from the AquaMatch
  colored dissolved organic matter (cDOM) and water color (WC) harmonization
  process (targets `a_AquaMatch_cdom_sites` and `a_AquaMatch_wc_sites`; Drive
  ids in `a_compile_sites/in/cdom_drive_ids.csv` and `wc_drive_ids.csv`) in
  addition to chlorophyll *a*, dissolved organic carbon, Secchi disc depth, and
  total suspended solids. The TSS Drive IDs were updated, and
  `a_compile_sites/in/readme.md` was updated to note the 2026-10-26 copy date.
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
- **Add a patch for empty string HUC8 codes**: `d_site_info_patch.Rmd` is a
  post-run patch that converts empty-string `HUCEightDigitCode` (and
  `assigned_HUC`) values to `NA` in the final site information file
  (`d_qa_stack/out/siteSR_site_information_v[qa_version].csv`) and recalculates
  `flag_HUC8` so that code 3 (HUC8 reported by the WQP but not assigned using
  the WBD) applies to sites of any type, not only estuaries. This is applied as
  a patch instead of a change to `a_sites_add_HUC8` so that `siteSR_id` and
  upstream targets are unchanged and the Earth Engine pull (`c_run_siteSR`) is
  not invalidated. The script writes a `_patched.csv` file next to the original
  and checks that the identifiers and row order are unchanged and that only
  `HUCEightDigitCode` and `flag_HUC8` differ. Only the site information file is
  patched; `a_all_site_locations` and `a_sites_with_NHD_info` (and the
  locations .csv) still contain the empty strings and the previous `flag_HUC8`
  logic until the fix is built into `a_sites_add_HUC8` ([#49](https://github.com/AquaSat/AquaMatch_siteSR/issues/49)).

### Changed
- `run_targets.Rmd` package installer now includes `RANN`, `googledrive`,
  `data.table`, `dataRetrieval`, `curl`, `ggrepel`, `viridis`, and `stringi`.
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
  data (3 or 4 decimals). `pCount_ir_glint` is now dropped in the QA step
  rather than when sorting.
- **Updated diagnostic column retention** (`d_Landsat_feather_files` and the
  HUC2-sorted .csv targets). The `pCount_*` mask diagnostic columns ending in
  `val`, `glint`, `thresh`, `zero`, `opac`, and `aero` were previously dropped
  from the HUC2 `.csv` files because they did not tally correctly ([#39](https://github.com/AquaSat/AquaMatch_siteSR/issues/39), [#40](https://github.com/AquaSat/AquaMatch_siteSR/issues/40));
  the tallies are fixed (see Fixed), so these columns are now retained, except
  `pCount_ir_glint`, which is 0 in every record (it is still calculated in
  Earth Engine but not exported; previous values should not be used). `.csv`
  and `.feather` files in `d_qa_stack/export` and `d_qa_stack/out` have more
  columns than in v2025-06-06 and are larger.
- **Feather files are read and written with `read_ipc_file()` and
  `write_ipc_file()`** (the -d- QA targets and the Drive helpers
  `export_single_target()` and `retrieve_target()`): `read_feather()` is
  deprecated and `write_feather()` superseded in {arrow} (warnings as of
  26.0.1). 

### Fixed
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
