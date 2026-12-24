# ClientDataSet DAT: format investigation

**Status:** one sample's byte layout and its use as a ClientDataSet packet are known; the complete packet grammar is not established and a dataset reader is not implemented.

## Control sample

Fixture: \`test/fixtures/sample-dataset.dat.base64\`.

Decoded observations:

- file size: 1207 bytes;
- bytes 0–15: \`96 19 E0 BD 01 00 00 00 18 00 00 00 35 00 00 00\`;
- printable metadata names include \`SHOW\`, \`FILTER_ID\`, \`GROUP_ID\`, \`SUB_ID\`, \`SGROUP_ID\`, \`GROUP_TITLE\`, \`FILTER_LIST\`, \`FILTER_KIND\`, \`FILTER_SOURCE\`, \`PRM_NAME\`, \`REFERENCE\`, \`TYPE\`, \`TABLE_NAME\`, \`LOOKUP_TABLE\`, \`DEF_VALUE\`, \`FTYPE\`, \`EXPR\`, \`REQUIRED\`, \`DOC_FILE\`, \`BASE_FILTER\`, \`USE_IN_JOIN\`, \`CLASS_ID\`, \`LEVEL\`, and \`DATA_SUBSET_CODE\`.

The first 16 bytes are exposed as opaque bytes. The DWORD-looking values have no assigned semantics. Printable runs do not prove field descriptor boundaries or record structure.

## Inspection utility

\`ClientDataSetDatProbe\` preserves the first 16 bytes and indexes printable ASCII runs with byte offsets. It is not a dataset decoder.

\`\`\`bash
dart run bin/medialog_pdf_creator.dart inspect-dat --input filters.dat
\`\`\`

## Reader implementation plan

1. Obtain multiple DAT packets with different field counts, record counts and value types.
2. Correlate binary differences with known schemas and values.
3. Establish field descriptor boundaries, types, sizes, flags and code pages.
4. Identify record blocks, null representation, variable-length values, memo/blob references and indexes.
5. Verify decoded values against a trusted ClientDataSet reader or known source values.
6. Add fixtures for empty, one-row and multi-row datasets.
7. Preserve unknown metadata and raw bytes.

A DAT reader is complete only after it decodes schema and records from multiple control files and the values can be independently verified.
