# Changelog

This file documents changes to the siteSR data product: the sites, records,
columns, and values in the published files. Changes to the workflow that do not
affect the data are not listed (see the commit history). Releases are tagged by
date (`vYYYY-MM-DD`) rather than semantic version, matching this repo's
[GitHub releases](https://github.com/AquaSat/AquaMatch_siteSR/releases). The
bookdown that documents this workflow is in the
[AquaMatch_lakeSR](https://github.com/AquaSat/AquaMatch_lakeSR) repository
(`bookdown/`).

## [Unreleased]

### Added
- **Sites from two additional AquaMatch parameters**: colored dissolved organic
  matter (cDOM) and water color (WC), in addition to chlorophyll *a*, dissolved
  organic carbon, Secchi disc depth, and total suspended solids.
- **New `flag_HUC8` value of 5** for sites more than 100 km from every HUC8
  polygon, mostly due to coordinates that are wrong as reported (e.g. a missing
  minus sign on the longitude). These sites were previously flagged 3 or 4. They
  remain in the site information file, but have no remote sensing data
  (`flag_RS_visible` is always 0).
- **New `flag_wb` value of 5 and `flag_fl` value of 6** for sites where the NHD
  waterbody or flowline lookup failed, which were previously reported as having
  no HUC8 assignment.
- **Sites with overlapping buffers share one Earth Engine extraction.**
  RS-visible sites are grouped when the 200 m buffers of every pair of sites in
  the group overlap by at least 75% (sites within ~79 m of each other) and the
  sites are attributed to the same NHD waterbody (Lake/Reservoir and Pond
  sites) or flowline (Stream and Ditch/Canal sites). Lake/Pond and Stream/Canal
  sites without an assigned feature are not grouped; Estuary and Other sites
  are grouped with sites of the same `harmonized_site_type`. Data are extracted
  at one site in the group (the "extraction site") and repeated for every site
  in the group.
  - Remote sensing data files have two new columns: `extraction_siteSR_id` and
    `flag_grouped_extraction`.
  - The site information file has new columns describing the group
    (`extraction_siteSR_id`, `n_sites_in_cluster`, `cluster_basis`,
    `dist_to_extraction_site_m`, `flag_grouped_extraction`) and the NHD and
    shoreline flags and distances at the extraction site (`extraction_flag_*`,
    `extraction_dist_*`). The extraction site's flags describe the area that was
    summarized, so they apply to every site in the group.
- **`flag_no_data` column in the site information file** identifies RS-visible
  sites without data (0 = has data, 1 = no data returned from Earth Engine, 2 =
  data returned but no records passed QA, NA = not RS-visible). In v2026-12-22,
  52,321 of 423,203 RS-visible sites are flagged 1 and 4,671 are flagged 2.
  Sites flagged 1 are mostly ocean and coastal sites, where the MERIT DEM used
  for the hillshade and hill shadow masks has no values, so all pixels are
  masked.
- **Data completeness checks**: failed WQP or NWIS site requests and failed Earth
  Engine tasks previously could leave out sites or data without an error. Site
  requests are now retried, and the pipeline stops if any state still fails.
  After the Earth Engine pull, the exported files are checked against the
  path-rows and sites that were sent, missing files are re-run, and the pipeline
  stops if any are still missing.

### Changed
- **`siteSR_id` values differ from earlier releases.** Ids are assigned by row
  number when sites are compiled, so the ids in this release do not match those
  in previous versions.
- **NHD waterbodies and flowlines are assigned from NHD Best Resolution for all
  sites.** Previously, NHDPlusV2 was used for CONUS, so NHD ids, attributes, and
  distances differ from earlier releases. The `wb_nhd_source` and
  `fl_nhd_source` columns were removed because all sites now use the same
  source.
- **Ditch/Canal sites are treated like River/Stream sites for flowline
  assignment**: flowline info is removed (`flag_fl` = 3) when the nearest
  flowline is > 500 m away.
- **Earth Engine pull extended to October 2026**: The previous release only included
  data through the end of 2024.
- **Earth Engine pull settings**: the hill shadow neighborhood is 100 pixels, the
  Landsat 8/9 aerosol band (Band 1) is no longer used to screen pixels for
  unrealistic values, and scene-level cloud filtering follows the
  `cloud_filter` setting.
- **Optical data are rounded by radiometric resolution**: 3 decimals for Landsat
  4/5/7, 4 for Landsat 8, and 5 for Landsat 9. Previously, all missions were
  rounded to 3 decimals, which produced exact 0 Nir values for ~2-3% of Landsat
  8/9 records and broke ratio-based band math. Rounding now happens before the
  NIR/SWIR filter, so the filter is applied to published values. Thermal data
  remain at 2 decimals. See the bookdown (`04-Landsat_C2_SRST.Rmd`,
  `06-post_hoc_qa.Rmd`) for details and caveats.
- **Diagnostic columns are rounded or stored as integers**: `prop_clouds` and
  `prop_hillShadow` are rounded to 4 decimals (previously unrounded),
  `mean_hillShade` to 2 decimals (previously 3 or 4), and `pCount_*` and
  `flag_*` columns are integers.
- **All `pCount_*` diagnostic columns are retained.** Those ending in `val`,
  `glint`, `thresh`, `zero`, `opac`, and `aero` were previously dropped from the
  HUC2 `.csv` files because they did not tally correctly
  ([#39](https://github.com/AquaSat/AquaMatch_siteSR/issues/39),
  [#40](https://github.com/AquaSat/AquaMatch_siteSR/issues/40); see Fixed).
  `pCount_ir_glint` is always 0 for DSWE1 and is rarely non-zero for DSWE1a (41
  of ~131 million records in v2026-12-22).
- **HUC2-sorted `.csv` files are no longer published to Drive.** The published files are
  the feather files (one per mission and DSWE type), the scene-level metadata,
  and the site information file, all labeled with the `qa_version` date.

### Fixed
- **The wrong UTM zone was used for sites in Alaska and Hawaii** (zones 1-9) when
  checking whether a site's buffer is contained in a path-row.
- **Sites that were missing or incorrectly included in the site list**: sites in
  the Northern Mariana Islands and sites with a missing datum are now included,
  and sites without a latitude or longitude are dropped.
- **`flag_HUC8` corrections**: empty HUC8 values from the WQP are treated as
  missing (flagged 1 or 4 rather than 2), and a value of 3 applies to any site
  type with a reported HUC8 that could not be assigned (previously only
  estuaries).
- **Unclosed double quotes in the site list**
  ([#45](https://github.com/AquaSat/AquaMatch_siteSR/issues/45)): double quotes
  and control characters are removed from text columns, and sites that become
  duplicates after this cleaning are dropped.
- **Landsat 8/9 aerosol mask was inverted**
  ([#47](https://github.com/AquaSat/AquaMatch_siteSR/issues/47),
  [lakeSR #66](https://github.com/AquaSat/AquaMatch_lakeSR/issues/66)):
  medium/high-aerosol pixels were *kept* and climatology/low-aerosol pixels were
  masked. Medium/high-aerosol pixels are now masked as documented, and
  `pCount_high_aero`, which was inverted in the same way, now counts them. **All
  Landsat 8/9 summaries in previous releases (e.g. v2025-06-06) are affected**;
  Landsat 4, 5, and 7 are not. In a test comparing v2025-06-06 with the
  corrected pull at the same locations (DSWE1, scenes through 2024-12-30), only
  ~30% of Landsat 8/9 site-scene records were common to both, mean `prop_clouds`
  fell from ~0.065 to ~0.017, and the share of records with a negative median
  Aerosol band fell from ~8.5% to ~0.9%. Landsat 5/7 records were 98.5% common
  with identical band values.
- **`prop_hillShadow` was inverted**: it reported the proportion of the buffer
  that was *illuminated*, not shaded as documented. Values in previous releases
  equal 1 minus the documented value. Masking of summarized pixels was not
  affected.
- **`pCount_unreal_val` and `pCount_sun_glint` were always 0**
  ([#39](https://github.com/AquaSat/AquaMatch_siteSR/issues/39),
  [#40](https://github.com/AquaSat/AquaMatch_siteSR/issues/40)) because they were
  tallied after the pixels they count had been masked. The `pCount_*` diagnostic
  tallies are now restricted to the DSWE water area for each variant after the
  hill shadow, cloud, and opacity/aerosol masks.
- **Scene-level metadata was not filtered for image quality**: scenes with image
  quality < 8 are now dropped from the metadata files (11,788 of 361,255 Landsat
  4/5/7 scenes and 45 of 172,374 Landsat 8/9 scenes in v2026-12-22). Site data
  were already filtered.

## [v2026-01-28] - 2026-01-28
Patched a single unclosed double quote in the `loc_id` column of the collated
site list (`a_all_site_locations_patch.Rmd`, [#45](https://github.com/AquaSat/AquaMatch_siteSR/issues/45)) and added the
2026-01-28 version of the file; the {targets} were unchanged.

## [v2026-01-16] - 2026-01-16
Revised the data usage and quality standards disclaimer.

[Unreleased]: https://github.com/AquaSat/AquaMatch_siteSR/compare/v2026-01-28...HEAD
[v2026-01-28]: https://github.com/AquaSat/AquaMatch_siteSR/releases/tag/v2026-01-28
[v2026-01-16]: https://github.com/AquaSat/AquaMatch_siteSR/releases/tag/v2026-01-16
