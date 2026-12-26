# tools/build/remap-runtime/source/tests/remap_runtime_macho_mutation_support.py
"""Shared fixtures of the mutation tests: behavioural boundaries of the bounded Mach-O signing-shape comparison."""

import importlib.util
from pathlib import Path
import struct
import sys
import unittest


SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_macho_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_macho.py",
)


SUBJECT = importlib.util.module_from_spec(SPEC)


sys.modules[SPEC.name] = SUBJECT


SPEC.loader.exec_module(SUBJECT)


X86_64, ARM64 = 0x01000007, 0x0100000C


FUTURE = 1e12


LINK_AT = 0x1000


def segment(name, vm, vm_size, offset, size, maxprot=5, initprot=5, sections=(), count=None):
    """One LC_SEGMENT_64; `sections` are (length, offset, alignment, flags)."""
    body = name.ljust(16, b"\0") + struct.pack(
        "<4Q4I",
        vm,
        vm_size,
        offset,
        size,
        maxprot,
        initprot,
        len(sections) if count is None else count,
        0,
    )
    for length, section_offset, alignment, flags in sections:
        row = bytearray(80)
        struct.pack_into("<QII", row, 40, length, section_offset, alignment)
        struct.pack_into("<I", row, 64, flags)
        body += bytes(row)
    return struct.pack("<II", 0x19, 8 + len(body)) + body


def command(kind, body=b""):
    return struct.pack("<II", kind, 8 + len(body)) + body


def signature_command(offset, length):
    return command(0x1D, struct.pack("<II", offset, length))


def code_directory(
    limit,
    *,
    flags=0,
    version=0x20400,
    hash_size=32,
    hash_type=2,
    platform=0,
    page_shift=12,
    special=0,
    pages=None,
    identifier=44,
    hashes=None,
    name=b"id\0",
    magic=0xFADE0C02,
):
    page = 1 << page_shift
    slots = (limit + page - 1) // page if pages is None else pages
    start = 44 + len(name) + special * hash_size
    hashes = start if hashes is None else hashes
    length = max(start + slots * hash_size, hashes + slots * hash_size if hashes > 0 else 0)
    header = struct.pack(
        ">9I4BI",
        magic,
        length,
        version,
        flags,
        hashes,
        identifier,
        special,
        slots,
        limit,
        hash_size,
        hash_type,
        platform,
        page_shift,
        0,
    )
    blob = header + name + bytes(length - 44 - len(name))
    return blob


def blob(magic, payload=b"x"):
    return struct.pack(">II", magic, 8 + len(payload)) + payload


def superblob(entries, *, magic=0xFADE0CC0, length=None, count=None, trailing=b""):
    """Tight superblob of (slot, blob) entries followed by `trailing` slack."""
    table = 12 + 8 * len(entries)
    index, body, at = b"", b"", table
    for slot, data in entries:
        index += struct.pack(">II", slot, at)
        body += data
        at += len(data)
    total = at if length is None else length
    head = struct.pack(">III", magic, total, len(entries) if count is None else count)
    return head + index + body + trailing


def signed_entries(limit, **kwargs):
    return [
        (0, code_directory(limit, **kwargs)),
        (2, blob(0xFADE0C01, b"requirement")),
        (0x10000, blob(0xFADE0B01, b"cms")),
    ]


def build(
    *,
    cpu=ARM64,
    subtype=0,
    signature=None,
    payload_extra=0,
    extra=(),
    link_vm=None,
    link_prot=(1, 1),
    padding=0,
    filetype=2,
    magic=b"\xcf\xfa\xed\xfe",
    fill=b"\xa5",
    link_payload=64,
):
    """Return a thin image; `signature` is a function of the code limit."""
    commands = [segment(b"__TEXT", 0x100000000, LINK_AT, 0, LINK_AT)]
    commands += list(extra)
    payload_end = LINK_AT + link_payload + payload_extra
    blob_bytes = None
    if signature is not None:
        offset = payload_end + padding
        blob_bytes = signature(offset)
        total = offset + len(blob_bytes)
    else:
        total = payload_end
    link_size = total - LINK_AT
    commands.append(
        segment(
            b"__LINKEDIT",
            0x100001000,
            (link_size + 0x3FFF) // 0x4000 * 0x4000 if link_vm is None else link_vm,
            LINK_AT,
            link_size,
            *link_prot,
        )
    )
    if blob_bytes is not None:
        commands.append(signature_command(payload_end + padding, len(blob_bytes)))
    body = b"".join(commands)
    header = magic + struct.pack("<7I", cpu, subtype, filetype, len(commands), len(body), 0, 0)
    data = bytearray(header + body)
    data += bytes(LINK_AT - len(data))
    data += fill * (payload_end - LINK_AT)
    data += bytes(padding)
    if blob_bytes is not None:
        data += blob_bytes
    return bytes(data)


def unsigned(**kwargs):
    return build(**kwargs)


def signed(**kwargs):
    kwargs.setdefault("signature", lambda limit: superblob(signed_entries(limit)))
    return build(**kwargs)


def adhoc(**kwargs):
    kwargs.setdefault("signature", lambda limit: superblob([(0, code_directory(limit, flags=2))]))
    return build(**kwargs)


def fat(images, *, cpus=None, alignments=None, gap=b"\0", trailing=b"", magic=b"\xca\xfe\xba\xbe"):
    cpus = cpus or [struct.unpack_from("<II", image, 4) for image in images]
    alignments = alignments or [14] * len(images)
    previous = 8 + 20 * len(images)
    rows, body = [], b""
    for image, (cpu, subtype), alignment in zip(images, cpus, alignments):
        unit = 1 << alignment
        offset = (previous + unit - 1) // unit * unit
        rows.append(struct.pack(">5I", cpu, subtype, offset, len(image), alignment))
        body += (gap * (offset - previous))[: offset - previous] + image
        previous = offset + len(image)
    return magic + struct.pack(">I", len(images)) + b"".join(rows) + body + trailing


def patched(data, offset, fmt, *values):
    out = bytearray(data)
    struct.pack_into(fmt, out, offset, *values)
    return bytes(out)


def command_position(data, kind, skip=0):
    position = 32
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        found, size = struct.unpack_from("<II", data, position)
        if found == kind:
            if not skip:
                return position
            skip -= 1
        position += size
    raise AssertionError("no such command")


class Clock:
    """Monotonic stand-in that counts its reads and can expire on a chosen one."""

    def __init__(self, expire_at=None):
        self.reads = 0
        self.expire_at = expire_at

    def __call__(self):
        self.reads += 1
        return 100.0 if self.expire_at is not None and self.reads >= self.expire_at else 0.0


class Base(unittest.TestCase):
    def refused(self, code, operation):
        with self.assertRaises(SUBJECT.MachORefusal) as caught:
            operation()
        self.assertEqual(caught.exception.code, code)
        self.assertEqual(str(caught.exception), code)

    def compare(self, original, result):
        return SUBJECT.compare_macho(original, result, FUTURE)


def fat_header_alignment(alignment):
    image = unsigned()
    return (
        b"\xca\xfe\xba\xbe"
        + struct.pack(">I", 1)
        + struct.pack(">5I", ARM64, 0, 28, len(image), alignment)
        + image
    )


def thin_fields(parsed):
    return {name: getattr(parsed, name) for name in SUBJECT._Thin.__dataclass_fields__}


def bare(commands, total=None, count=None):
    """Header plus raw command bytes and nothing else."""
    body = b"".join(commands)
    header = struct.pack(
        "<7I",
        ARM64,
        0,
        2,
        len(commands) if count is None else count,
        len(body) if total is None else total,
        0,
        0,
    )
    return b"\xcf\xfa\xed\xfe" + header + body
