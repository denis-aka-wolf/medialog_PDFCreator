# Development roadmap

## Stage 0. Foundation

- [x] Create the Dart package scaffold.
- [x] Define strict visual-fidelity acceptance criteria.
- [x] Implement bounds-checked binary cursor.
- [x] Implement the TDBREQUEST envelope reader.
- [x] Implement a generic TPF0 reader for observed value tags and collections.
- [x] Add a typed TDBRequest mapper.
- [x] Add a conservative DAT byte probe and CLI inspection command.
- [x] Define a typed document source reference (`type=TEMPLATE`, `id=TEMPLATE_ID`).
- [ ] Run Dart formatter, analyzer and the full test suite in an environment with Dart SDK.
- [ ] Audit every source file and CLI scenario.

## Stage 1. Complete static-query import

- [ ] Expand REQ/R1 fixtures: additional value types, nested components, unknown properties and boundary cases.
- [ ] Verify all TPF0 value tags against independent binary fixtures.
- [ ] Establish ANSI code-page handling and unrecognized Delphi stream structures.
- [ ] Implement resolver for related R<ID> resources.
- [ ] Recover the ClientDataSet DAT packet grammar and implement a full reader.
- [ ] Build a complete query model including parameters and all sections.
- [ ] Add round-trip/fixture checks where serialization behavior is established.

## Stage 2. Data access

- [ ] Implement SQL compilation from the typed query model.
- [ ] Compare generated SQL with control queries.
- [ ] Implement a SQL Server adapter with parameter binding.
- [ ] Support result datasets and error handling.
- [ ] Keep credentials out of logs and generated artifacts.

## Stage 3. First end-to-end document

Choose one document for which all input material and an original PDF are available.

Required materials: REQ, DAT and related resources; parameter values; source layout and its resources; anonymized data snapshot; reference PDF; font and runtime environment details.

- [x] Implement TEMPLATE lookup by `TEMPLATE_ID` and virtual-disk path resolution from `VIRTUAL_DISKS`.
- [x] Implement direct EXE/CLI startup parameters for `TEMPLATE` and output path.
- [x] Implement static RTF → PDF conversion through Microsoft Word.
- [ ] Verify connection/config discovery and template lookup against a real installation.
- [x] Select RTF as the first supported template family.
- [ ] Determine and implement the record-context contract for `TABLENAME`, `LOC_REQ_ID` and `MOTCONSU_FLDR_TYPES_ID`.
- [ ] Implement dynamic `##Field##` workers and expression evaluation.
- [ ] Implement separate header/footer resource resolution.
- [x] Inventory and classify the supplied HED/RTF/RVF and separate header/footer fixtures.
- [ ] Implement HED parsing, including nested streams and external length-prefixed blocks.
- [ ] Decode the segmented C049/C050 graphic payloads and validate their relationship to the HMETAFILE construction paths.
- [ ] Implement an RVF reader as a separate RichView format adapter.
- [ ] Implement a minimal parser for the HED format.
- [ ] Create a document intermediate representation preserving geometry, styles, fonts, expressions and page breaks.

## Stage 4. PDF and visual fidelity

- [x] Add an initial PDF backend for positioned text and rectangles.
- [ ] Implement exact font loading/embedding, images, lines, tables and transforms.
- [ ] Add visual regression fixtures for the `TEM7200` RTF/RVF pair and the `T7235.rtf` file with embedded WMF images.
- [ ] Implement pagination and exact positioning.
- [ ] Add raster and text comparison.
- [ ] Achieve reproducible PASS on the first golden fixture.

## Stage 5. Format expansion

After the first verified end-to-end result: RPTGEN, FastReport, RTF/HED and computed fields, batch contexts and execution.

## Stage 6. Operational readiness

- [ ] Deterministic logs and exit codes.
- [x] CLI/headless render for static RTF TEMPLATE documents.
- [ ] Batch rendering.
- [ ] Isolate failures per document and support retries.
- [ ] Packaging and distribution.
- [ ] Regression corpus.

Tests that have not been run are never marked as passed.
