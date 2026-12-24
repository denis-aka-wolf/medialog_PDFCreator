# Format implementation status

| Format/workflow | Input | Implementation status |
|---|---|---|
| Static query | REQ + DAT + R<ID> | Partial: TDBREQUEST envelope, generic TPF0 reader, typed TDBRequest mapper, DAT byte probe and CLI inspection; DAT dataset decoding is not implemented |
| RPTGEN | RPT + related resources | Not started |
| FastReport | FR3 | Not started |
| Document templates | RTF/HED + fields and resources | Partial: TEMPLATE SQL lookup, virtual-disk file resolution and static RTF → PDF through Microsoft Word; HED and dynamic workers are not implemented |
| Batch jobs | batch description + parameters/context | Not started |

## Implemented

- \`DocumentSourceRef\` represents a document source by type and database ID; the current discriminator is \`TEMPLATE\`.
- \`ByteCursor\` provides bounds-checked little-endian reads.
- \`TDbRequestEnvelope\` parses the observed 20-byte wrapper and checks payload length.
- \`Tpf0Reader\` reads a root component, properties, collections, sets and known typed values.
- ANSI short strings and long strings are preserved as raw bytes where they may contain code-page-dependent text.
- Extended-precision values are preserved as raw bytes.
- \`TDbRequest.fromComponent\` exposes typed Select/From/Where/Group/Order sections and retains original properties.
- \`TDbRequestReader\` combines envelope and TPF0 parsing.
- \`ClientDataSetDatProbe\` reports the first 16 bytes as opaque header bytes and indexes printable ASCII runs. It is an inspection aid, not a dataset decoder.
- CLI commands: \`inspect --input FILE --typed\` and \`inspect-dat --input FILE\`.

Tests are prepared but are not marked as passed: Dart SDK execution and analyzer results have not been confirmed.

## Current limitations

- TPF0 support is limited to observed value tags and component-stream forms.
- Unknown value tags and unrecognized Delphi stream structures fail with diagnostics.
- The typed mapper does not implement SQL semantics.
- DAT field descriptors, record blocks, null maps and value encodings are not decoded.
- SQL is neither generated nor executed.
- The \`TEMPLATE\` database record and virtual-disk/resource resolver are not implemented; the source reference contract does not yet load a physical template.
- Layouts are not interpreted and PDF output is not generated.
