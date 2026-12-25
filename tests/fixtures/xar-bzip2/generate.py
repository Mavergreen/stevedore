#!/usr/bin/env python3
# platform: host-agnostic -- run by hand only, with python3, to write the committed fixtures; the tests need no python3
#   usage: python3 -I tests/fixtures/xar-bzip2/generate.py
#          Writes flat component pkgs shaped like Apple's 10.9 update pkgs: Bom and PackageInfo encoded
#          application/x-bzip2, a Payload stored as a bzip2 odc cpio and a Scripts stored as a bzip2 odc cpio.
#          good.pkg reads; oversize.pkg's PackageInfo decodes past its declared size; corrupt.pkg's Bom
#          bytes are damaged under a matching archived checksum; bomb.pkg's Scripts expands past 64 MiB;
#          truncated.pkg's Bom stream stops short, trailing.pkg's has bytes after its end and empty.pkg's
#          is 0 bytes long, each under a matching archived checksum.
#          Regenerate them only on purpose, and say so in the commit.
import bz2
import hashlib
import os
import struct
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
TRAILER = "TRAILER!!!"
PACKAGE_INFO = (b'<?xml version="1.0" encoding="utf-8"?>\n<pkg-info identifier="test.bzip2" version="1" install-location="/">\n'
                b' <payload installKBytes="1" numberOfFiles="4"/>\n</pkg-info>\n')
BOM = b"".join(b"BOMStore entry %d of the bzip2 package\n" % i for i in range(300))
EVERY_BYTE = bytes(range(256))
POSTINSTALL = b"#!/bin/sh\nexit 0\n"


def odc(entries):
    out = b""
    for ino, (name, mode, data) in enumerate(entries + [(TRAILER, 0, b"")], 1):
        n = name.encode() + b"\0"
        out += b"070707" + b"%06o%06o%06o%06o%06o%06o%06o%011o%06o%011o" % (
            0, ino if name != TRAILER else 0, mode, 0, 0, 1, 0, 1700000000 if name != TRAILER else 0, len(n), len(data))
        out += n + data
    return out


def bz(data):
    return bz2.compress(data, 9)


def sha1(b):
    return hashlib.sha1(b).hexdigest()


def xar(entries):
    """entries: (name, stored bytes, extracted bytes, encoding style, declared size or None)"""
    heap = b""
    files = ""
    for i, (name, stored, extracted, style, size) in enumerate(entries, 1):
        files += (
            ' <file id="%d">\n  <name>%s</name>\n  <type>file</type>\n  <mode>0644</mode>\n  <data>\n'
            '   <archived-checksum style="sha1">%s</archived-checksum>\n'
            '   <extracted-checksum style="sha1">%s</extracted-checksum>\n'
            '   <encoding style="%s"/>\n   <size>%d</size>\n   <offset>%d</offset>\n   <length>%d</length>\n'
            '  </data>\n </file>\n'
        ) % (i, name, sha1(stored), sha1(extracted), style,
             len(extracted) if size is None else size, 20 + len(heap), len(stored))
        heap += stored
    toc = ('<?xml version="1.0" encoding="UTF-8"?>\n<xar>\n <toc>\n'
           '  <checksum style="sha1">\n   <size>20</size>\n   <offset>0</offset>\n  </checksum>\n'
           + files + ' </toc>\n</xar>\n').encode()
    z = zlib.compress(toc, 9)
    header = b"xar!" + struct.pack(">HHQQI", 28, 1, len(z), len(toc), 1)
    return header + z + hashlib.sha1(z).digest() + heap


def component(package_info_size=None, bom_stored=None, scripts_cpio=None):
    payload = bz(odc([(".", 0o40755, b""), ("./usr", 0o40755, b""), ("./usr/lib", 0o40755, b""),
                      ("./usr/lib/libexample.dylib", 0o100644, EVERY_BYTE)]))
    scripts = bz(scripts_cpio if scripts_cpio is not None else odc([(".", 0o40755, b""), ("./postinstall", 0o100755, POSTINSTALL)]))
    return xar([
        ("Bom", bz(BOM) if bom_stored is None else bom_stored, BOM, "application/x-bzip2", None),
        ("Payload", payload, payload, "application/octet-stream", None),
        ("Scripts", scripts, scripts, "application/octet-stream", None),
        ("PackageInfo", bz(PACKAGE_INFO), PACKAGE_INFO, "application/x-bzip2", package_info_size),
    ])


def damaged(b):
    mid = len(b) // 2
    return b[:mid] + bytes([b[mid] ^ 0xff]) + b[mid + 1:]


pkgs = {
    "good.pkg": component(),
    "oversize.pkg": component(package_info_size=len(PACKAGE_INFO) - 1),
    "corrupt.pkg": component(bom_stored=damaged(bz(BOM))),
    "truncated.pkg": component(bom_stored=bz(BOM)[:-10]),
    "trailing.pkg": component(bom_stored=bz(BOM) + b"after the end"),
    "empty.pkg": component(bom_stored=b""),
    "bomb.pkg": component(scripts_cpio=odc([(".", 0o40755, b""), ("./zeros", 0o100644, bytes(65 << 20))])),
}
with open(os.path.join(HERE, "sha256"), "w") as sums:
    for name, data in pkgs.items():
        with open(os.path.join(HERE, name), "wb") as f:
            f.write(data)
        sums.write("%s %s\n" % (hashlib.sha256(data).hexdigest(), name))
