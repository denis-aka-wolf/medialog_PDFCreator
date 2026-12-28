# Format implementation status

| Format/workflow | Input | Implementation status |
|---|---|---|
| Static query | REQ + DAT + R<ID> | Partial: TDBREQUEST envelope, generic TPF0 reader, typed TDBRequest mapper, DAT byte probe and CLI inspection; DAT dataset decoding is not implemented |
| RPTGEN | RPT + related resources | Not started |
| FastReport | FR3 | Not started |
| Document templates | RTF/HED/RVF + fields and resources | Partial: TEMPLATE SQL lookup, virtual-disk file resolution and static RTF → PDF through Microsoft Word; HED/RVF readers, external header/footer resources and dynamic workers are not implemented |
| Batch jobs | batch description + parameters/context | Not started |

## Template file fixtures

- Supplied fixtures now include separate HED, RTF and RVF samples, including standalone header/footer HED files.
- The file-family inventory and format distinctions are documented in [template-file-families.md](template-file-families.md).
- RVF is a separate RichView serialization; no RVF reader is implemented.
- The `TEM6777.HED` fixture has segmented C050 (25 chunks, 1,575,420 payload bytes) and C049 (18 chunks, 1,128,692 payload bytes) graphic areas. C050 is a validated WMF memory metafile after a 40-byte outer prefix; C049 is a 577 × 489, 32-bpp BI_BITFIELDS raster after its 40-byte prefix. Neither application-level graphic decoder is implemented.
- `T7235.rtf` is a standard RTF with two embedded WMF picture groups; the current GitHub fetch representation transforms the bytes, so byte-exact checks must use a raw local copy.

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
- C050 contains a standard WMF memory metafile after its 40-byte HED prefix: METAHEADER + META_SETWINDOWORG + META_DIBSTRETCHBLT (24-bit BI_RGB DIB, 773 × 679) + META_EOF. The WMF record lengths and image stride validate exactly.
- C049 contains a 40-byte HED prefix, a 40-byte BITMAPINFOHEADER (577 × 489, 32 bpp, BI_BITFIELDS), and 1,128,612 bytes of raster data (`577 × 489 × 4`). The bytes previously interpreted as three color masks are part of the raster body in this fixture. The consuming API and bitmap object lifecycle remain unverified.
