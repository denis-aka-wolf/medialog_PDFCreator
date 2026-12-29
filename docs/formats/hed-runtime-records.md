# HED runtime records and ordered text fragments

This document records the parts of the native H5KRNL32 reader that are now
represented as typed structures in PDF Creator. It deliberately separates
serialized fields from their still-unknown visual meaning.

## C001

The first four payload bytes are exposed as `leadingDword`; the complete
payload is retained. In HEAD79 and FOOT79 this value equals the number of C042
records (1 and 5). In T7593 the value is 292 while the complete stream contains
291 C042 records. Therefore it is not exposed as a universal text count or
page count.

## C013

The observed fixed payload is exactly 53 bytes:

| Offset | Size | Representation |
|---:|---:|---|
| 0 | 2 | WORD resource index |
| 2 | 10 | Five WORD parameters, in original order |
| 12 | 1 | Marker byte |
| 13 | 40 | Opaque resource block |

The resource block contains printable strings such as Arial and Times New
Roman in inspected samples. The parser exposes printable ASCII runs only as
observations. It does not infer a font family, size, weight, charset, or style
from the five WORD values or marker. The complete payload and resource block
remain available.

The same 53-byte structure occurs inside C05C resource catalogs. The existing
C05C decoder validates the 28-byte header, uses its last WORD as the number of
53-byte entries, and retains the remaining tail without interpretation.

## C01C

C01C has an empty payload in the inspected samples. It is not a no-op: the
H5KRNL32 handler updates internal element/document state. PDF Creator now
represents it as a typed control record and does not silently discard
it. This name describes its role as a control point in the observed stream,
not a claim that it always starts or ends a visual paragraph.

## C05B, C05C and C05E external blocks

All three IDs use a four-byte DWORD length in the record payload followed by
that many bytes outside the record envelope in the inspected T7593 sample.
The reader consumes and retains the complete external byte range, including
its original offset and length.

T7593 contains:
- two C05B blocks: 489 and 444 bytes;
- two C05C blocks: 3,441 and 3,129 bytes;
- two C05E blocks: 1,312 and 968 bytes.

C05B text-marker extraction remains specific to C05B. C05C is parsed as a
resource catalog. C05E is preserved as an external block only; its contents
are not assigned a semantic type.

## Ordered C042 fragment context

`HedTextFlowAnalyzer` produces an ordered candidate for each C042 record in
one HED stream. Each recursive stream inventory now includes this flow index,
and the diagnostic PDF prints the per-fragment context alongside the raw
record values. Each candidate retains:
- the complete typed C042 payload;
- the nearest preceding C040 state record;
- the nearest preceding C041 expression reference;
- the nearest preceding C019 record;
- the nearest preceding C01C control record;
- record identifiers and zero-region lengths between this C042 and the previous C042.

These are proximity/context links only. They do not prove that the preceding
record supplies coordinates, font attributes, paragraph properties, or the
value of the text fragment. Nested C04B/C04D streams are analyzed separately
and are never merged into the parent text sequence.

## Confirmed sample counts

| Sample | C013 | C040 | C041 | C042 | C01C |
|---|---:|---:|---:|---:|---:|
| HEAD79 | 3 | 1 | 0 | 1 | 1 |
| FOOT79 | 3 | 12 | 0 | 5 | 5 |
| T7593 root | 49 | 326 | 44 | 291 | 291 |

T7593's C001 leading DWORD is 292. The mismatch with its 291 C042 records is
preserved as an observation rather than normalized away.

## What this does not implement

These structures do not yet establish a conversion from HED to page geometry.
In particular, the five C013 WORD parameters, the ten C040 WORD values, the
C041 parameter tuple, and the C042 leading WORD are not translated into
coordinates, dimensions, font sizes, font indexes, line spacing, or page
breaks. C013-to-C042 resource lookup is not assumed: the native code shows
related indexed runtime structures, but identity of their owning containers
has not been proven.

A faithful renderer still requires the downstream consumers of these runtime
structures, page and paragraph flow, text measurement, image placement,
tables, dynamic expression evaluation, and HEAD/FOOT composition.


## Исследование исходного движка

Машинный код H5KRNL32, таблица dispatch, обработчики C013/C040/C041/C042,
bounded reader и ограничения по связи runtime-таблиц документированы в
[исследовании MyMED: C05E, C013 и полный текстовый поток](https://github.com/denis-aka-wolf/MyMed/blob/main/docs/reverse-engineering/152-hed-c05e-c013-and-complete-text-flow.md).


## C03E expression definitions: optional trailing byte

Runtime template loading has now exposed 12- and 14-byte C03E payloads. The
14-byte record at runtime offset 0x739 is structurally consistent with the
WORD-based variants: a WORD index followed by six WORD values, without a
trailing BYTE. Its field semantics remain unknown.

| Payload size | WORD index | WORD values | Trailing BYTE |
|---:|---:|---:|---|
| 12 | 2 bytes | 5 | absent |
| 13 | 2 bytes | 5 | present |
| 14 | 2 bytes | 6 | absent |
| 17 | 2 bytes | 7 | present |
| 21 | 2 bytes | 9 | present |

The WORD values remain opaque and are retained in order. The trailing BYTE is
now nullable: absence is represented as null, not fabricated as zero. The
parser accepts only these six structurally consistent sizes. Other lengths
remain rejected pending binary evidence.

The runtime errors at offsets 0x713 and 0x739 confirm 12- and 14-byte records
in the loaded template. As with the earlier 21-byte observation, the loaded
template should not be assumed byte-identical to the repository copy of
TEM7624.HED.
