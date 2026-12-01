# Copyright (C) 2026 Darling Developers
# Writes Assets-data.car, a small compiled asset catalog written by hand, not by actool, with data sets (what
# NSDataAsset reads) and one image. It uses the store and tree writer of make-multileaf-car.py; see there for which
# fields are placeholders.
#
# A data set's rendition, as actool writes it (read from the catalog of Microsoft Teams' notification service, whose
# data sets are mp3 files): layout 1000; TLV entries 1004 (8 bytes), 1005 (the type identifier: its length, a reserved
# word, the UTF-8 string with its NUL) and 1006 (1); then a "DWAR" block: the magic, flags 0 (uncompressed), the length
# and the bytes.
#
# The catalog (identifier in parentheses):
#   chime (1)   data, public.mp3, the 40 bytes "ID3" + bytes 3..39 (i * 7 % 256)
#   Notes (2)   data, public.plain-text, "hello, data set\n"
#   Red (3)     image, ARGB 1 x 1, red
# tests/appkit-data-asset.m holds the same values. macOS's CoreUI does not read this file (it has no CARHEADER and
# its trees are libbom's, not actool's); the format of the data renditions is checked against the catalog of Microsoft
# Teams' notification service instead (notes in tests/appkit-data-asset.m).
#
# Usage: make-data-car.py [output path]    (default: Assets-data.car next to this script)
import importlib.util
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('multileaf', os.path.join(here, 'make-multileaf-car.py'))
ml = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ml)

LAYOUT_DATA = 1000


def tlv(tag, payload):
    return ml.le32(tag) + ml.le32(len(payload)) + payload


def data_rendition(uti, payload):
    entries = tlv(1004, bytes(6) + b'\x80\x3f') + \
        tlv(1005, ml.le32(len(uti) + 1) + ml.le32(0) + uti + b'\0') + tlv(1006, ml.le32(1))
    header = bytearray(184)
    header[0:4] = b'ISTC'
    header[4:8] = ml.le32(1)
    header[20:24] = ml.le32(100)
    header[36:38] = ml.le16(LAYOUT_DATA)
    header[40:40 + len(b'CoreStructuredImage')] = b'CoreStructuredImage'
    header[168:172] = ml.le32(len(entries))
    header[172:184] = ml.le32(1) + ml.le32(0) + ml.le32(12 + len(payload))
    return bytes(header) + entries + b'DWAR' + ml.le32(0) + ml.le32(len(payload)) + payload


CHIME = b'ID3' + bytes(i * 7 % 256 for i in range(3, 40))
NOTES = b'hello, data set\n'


def build():
    blocks = ml.Blocks()
    key_format = b'tmfk' + ml.le32(1) + ml.le32(2) + ml.le32(ml.ATTRIBUTE_SCALE) + ml.le32(ml.ATTRIBUTE_IDENTIFIER)
    facets = ml.add_tree(blocks, ml.leaf((b'chime', ml.facet(1)), (b'Notes', ml.facet(2)), (b'Red', ml.facet(3))))
    renditions = ml.add_tree(blocks, ml.leaf(
        (ml.rendition_key(1), data_rendition(b'public.mp3', CHIME)),
        (ml.rendition_key(2), data_rendition(b'public.plain-text', NOTES)),
        (ml.rendition_key(3), ml.rendition(1, 1, ml.PIXEL_FORMAT_ARGB, 0, ml.argb((255, 0, 0, 255)))),
    ))
    key_format_block = blocks.add(key_format)
    variables = [(b'FACETKEYS', facets), (b'KEYFORMAT', key_format_block), (b'RENDITIONS', renditions)]

    body = bytearray()
    entries = [(0, 0)]
    for data in blocks.data[1:]:
        entries.append((32 + len(body), len(data)))
        body += data
        body += b'\0' * (-len(body) % 4)
    index = ml.be32(len(entries)) + b''.join(ml.be32(address) + ml.be32(length) for address, length in entries)
    index += ml.be32(0) + bytes(16)
    var_data = ml.be32(len(variables))
    for name, block in variables:
        var_data += ml.be32(block) + bytes((len(name),)) + name
    index_offset = 32 + len(body)
    variables_offset = index_offset + len(index)
    header = b'BOMStore' + ml.be32(1) + ml.be32(len(entries)) + ml.be32(index_offset) + ml.be32(len(index)) + \
        ml.be32(variables_offset) + ml.be32(len(var_data))
    return header + bytes(body) + index + var_data


if __name__ == '__main__':
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, 'Assets-data.car')
    with open(path, 'wb') as f:
        f.write(build())
