# Document template file families

This document records the supplied binary fixtures and the format distinctions that affect the renderer. File extensions and filename prefixes are useful clues, but they are not sufficient format identifiers.

## Fixture inventory

| File | Observed family | Notes |
|---|---|---|
| `HEAD79.HED` | HED | Small standalone header resource sample |
| `FOOT79.HED` | HED | Matching footer resource sample |
| `T7593.HED` | HED | Template sample with nested streams, expressions and external resource blocks |
| `TEM6777.HED` | HED | Large template sample containing many graphic-related records |
| `T6622.rvf` | RVF | Compact RichView serialization |
| `TEM7200.rvf` | RVF | Larger RichView serialization with style, page and table data |
| `TEM7200.rtf` | RTF | Standard RTF header, font/color tables and embedded header/footer groups |
| `T7235.rtf` | RTF | Standard RTF with two embedded WMF picture groups; GitHub file retrieval needs byte reconstruction |

The samples are stored under `docs/`. Keep the originals unchanged and use copies when constructing reduced test fixtures.

## Format distinctions

### HED

HED is a binary record format. The common record envelope is little-endian WORD record ID followed by WORD payload length and payload bytes, but that rule is not sufficient for the entire file.

Observed HED structures include:

- ordinary records such as C001, C013, C040, C041 and C042;
- nested record streams inside C04B/C04D, with an inner DWORD length and their own C001 header;
- records C05B/C05C/C05E whose four-byte payload declares an additional external block length;
- graphic-related C049/C050 records with large payloads, often at the 0xFFFF WORD-length limit.

The nested C04B and C04D streams are not guaranteed to be identical. In one fixture they are byte-for-byte copies; in another they contain different record counts and text content. A parser must treat each nested stream as an independent bounded reader.

The large fixture contains two segmented graphic areas: 25 consecutive C050 chunks (1,575,420 payload bytes) and 18 consecutive C049 chunks (1,128,692 payload bytes). Each chunk uses the ordinary WORD-length envelope and the final chunk contains the remainder after 65,535-byte segments. C050 begins with a 40-byte prefix whose final DWORD equals the remaining body length; after that prefix, its body is a validated standard WMF memory metafile. C049 contains a 40-byte prefix, a 40-byte BITMAPINFOHEADER (32 bpp, BI_BITFIELDS, 577 × 489), and exactly 1,128,612 bytes of raster data. The apparent mask values previously noted are pixel bytes, not a separately established mask block. C049's final graphics API and object lifecycle are not yet established. Preserve raw payloads.

HED is not RTF and must not be sent through an RTF parser or a Word-based RTF conversion path.

### RTF

A standard RTF fixture begins with `{\rtf` and uses RTF control words and groups. The supplied `TEM7200.rtf` has the expected `{\rtf1\ansi\deff0` prefix, font and color tables, and embedded `header` and `footer` groups.

Embedded RTF header/footer groups are part of that RTF document. They are distinct from separate HED header/footer files.

The supplied `T7235.rtf` reconstructs to standard RTF. The current GitHub file-fetch result is a transformed UTF-8 representation: each decoded Unicode codepoint corresponds to a 16-bit big-endian pair from the original stream. Rebuilding those pairs produces a stream beginning with `{\rtf1\ansi\deff0}` and containing `\fonttbl`, `\header`, `\footer` and two `\pict\wmetafile8` groups. No dynamic field markers were found. The reconstructed stream is 376,808 bytes, one byte larger than the GitHub directory metadata, so byte-exact fixture verification must use the raw local file rather than the transformed fetch result. This is a graphic-bearing RTF fixture, not an unknown format. An extension alone must never trigger the RTF parser.

### RVF

RVF is a separate RichView serialization, not another spelling of RTF. The supplied `T6622.rvf` and `TEM7200.rvf` begin with text-like control records such as:

- `-8 1 3`
- `-7 0 -1 0 0 0 0 16777215`
- `-9 2 0 0 2 0 ...`

The files contain serialized text and paragraph styles, font names, modified-property lists, page dimensions and margins, header/footer-related names, and table/cell properties. The larger fixture contains substantially more table data. The same-basename pair `TEM7200.rvf` and `TEM7200.rtf` contains matching text sections (21.2.5 and 34–37), strongly suggesting alternate serializations or close variants of the same logical document; compare layout and styles before assuming equivalence.

RVF needs its own reader and document adapter. It must not be passed to the RTF parser. Its presence in the fixture corpus does not by itself establish that RVF is a primary template-file option in every workflow. The same-basename pair `TEM7200.rvf` and `TEM7200.rtf` contains matching text sections (21.2.5 and 34–37), strongly suggesting alternate serializations or close variants of the same logical document. Treat the pair as a useful cross-format fixture, but do not assume all layout/style data is identical until compared.

## Filename observations

The fixture set contains both `T<ID>` and `TEM<ID>` names, plus the distinct `HEAD<ID>` and `FOOT<ID>` pair. Do not assume that every template is named `TEM<TEMPLATE_ID>`, or reconstruct a physical filename from the database ID alone. The authoritative physical name must come from the source metadata, and the renderer must resolve it through the configured storage mapping.

The `HEAD79.HED` and `FOOT79.HED` samples are a concrete pair of separate header/footer assets. Their contents differ: the footer sample has more text and layout records than the header sample. Keep them as separate inputs and preserve their ordering/role when combining a document.

## Renderer requirements

1. Detect and validate the actual format before selecting a parser. Do not trust the extension by itself.
2. Keep HED, RTF and RVF as separate input adapters.
3. Model separate header/footer assets independently from header/footer groups embedded inside RTF or RVF.
4. Use bounded readers for every HED root stream, nested stream and external block. Reject overflow and truncated payloads.
5. Preserve unknown HED record IDs and payload bytes for diagnostics; do not silently discard unsupported content.
6. Use `T7235.rtf` as a graphic-bearing RTF fixture after verifying its raw local bytes; the current GitHub fetch representation is transformed.

## Current implementation status

The application does not yet parse HED or RVF. The existing RTF conversion path is only for the already-supported static RTF subset; it does not imply support for dynamic fields, external header/footer assets, or arbitrary RTF variants. A format is complete only after the supplied fixtures can be parsed and the rendered output passes visual comparison against a reference PDF.

### Refined C049/C050 payload layout

- `TEM6777.HED` contains 18 top-level C049 chunks totaling 1,128,692 payload bytes and 25 top-level C050 chunks totaling 1,575,420 payload bytes. Every chunk except the last in each series has a 65,535-byte payload.
- C049 is exactly 40 bytes of outer prefix + 40-byte BITMAPINFOHEADER + 1,128,612 bytes of image data. The header reports 577 × 489, 32 bpp, BI_BITFIELDS, and `biSizeImage=1,128,612`; `577*489*4` confirms the payload length. Do not insert presumed color masks: the bytes previously mistaken for masks are part of the image body in this fixture.
- C050 has a 40-byte prefix; its DWORD at offset +36 equals the remaining body length (1,575,380 bytes). The body is a validated WMF memory metafile with META_SETWINDOWORG, META_DIBSTRETCHBLT (773 × 679, 24-bit BI_RGB DIB), and META_EOF.
- The H5KRNL32 helper at RVA 0x19C30 has short and long branches split at 0xFFFF and uses reader RVA 0x413B0 for chunked copying. The explicit C048/C049 marker call is at RVA 0x18F14, not 0x18E36. Its exact relationship to the top-level C049 chunks is unproven; TEM6777.HED has no separate top-level C048 record. The current evidence does not establish that the C049 handler calls the same graphics API as C050.
- HED parsing must first respect top-level WORD-length records, then validate the C049/C050 internal prefix/body lengths independently. Preserve raw bytes on mismatch.
### C050 contains a validated WMF memory metafile

The 25 C050 payload chunks reconstruct to 1,575,420 bytes. After the 40-byte outer HED prefix, the remaining 1,575,380 bytes form a structurally valid WMF:
- METAHEADER: type 1, header size 9 WORDs, version 0x0300, total size 787,690 WORDs, zero objects, maximum record 787,673 WORDs, zero parameters.
- Exactly three records: META_SETWINDOWORG (5 WORDs), META_DIBSTRETCHBLT (787,673 WORDs), and META_EOF (3 WORDs). Record sizes plus the 9-WORD METAHEADER exactly equal `mtSize`; EOF ends exactly at the end of the WMF body.
- The DIB inside META_DIBSTRETCHBLT has a 40-byte BITMAPINFOHEADER: 773 × 679, 24 bpp, BI_RGB, `biSizeImage=1,575,280`.
- DWORD-aligned row stride is 2,320 bytes (`773*3` rounded up to 4); 2,320 × 679 equals the exact image size. Pixel data begins at WMF body offset 94 and ends exactly before META_EOF.

Therefore this C050 fixture is definitively an HED 40-byte prefix followed by a standard WMF memory metafile containing one DIBSTRETCHBLT. It is not EMF. The outer 40-byte HED prefix remains proprietary and its fields are not yet decoded. A WMF parser/rasterizer can be used after validating and stripping that prefix.