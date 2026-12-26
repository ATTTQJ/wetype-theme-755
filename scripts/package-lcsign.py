#!/usr/bin/env python3
"""Create the single LCSign split DEB from a tested arm64 WeTypeTheme build."""

import argparse
import gzip
import hashlib
import io
from pathlib import Path
import plistlib
import re
import struct
import tarfile


# Verified against the original WeType 4.0.2 (755) and 4.0.4 (759) bundle plists.
# Each dylib must have exactly its own bundle filter; never include Universal.
TARGET_BUNDLES = {
    "WeTypeTheme": "com.tencent.wetype",
    "WeTypeTheme-Action": "com.tencent.wetype.actionExtension",
    "WeTypeTheme-Widget": "com.tencent.wetype.widget",
    "WeTypeTheme-Keyboard": "com.tencent.wetype.keyboard",
    "WeTypeTheme-Share": "com.tencent.wetype.shareExtension",
    "WeTypeTheme-VoiceWidget": "com.tencent.wetype.liveActivity",
}
DIRECTORIES = (
    "./var",
    "./var/jb",
    "./var/jb/Library",
    "./var/jb/Library/MobileSubstrate",
    "./var/jb/Library/MobileSubstrate/DynamicLibraries",
)
PREFIX = DIRECTORIES[-1] + "/"
PACKAGE = "local.wetypetheme.lcsign.split"
AR_NAMES = ("debian-binary", "control.tar.gz", "data.tar.gz")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def verify_dylib(data, name, version):
    """Require thin arm64 MH_DYLIB, the matching install name and version string."""
    require(len(data) >= 32, f"{name}: truncated Mach-O")
    magic, cpu, subtype, filetype, ncmds, sizeofcmds = struct.unpack_from("<6I", data)
    require((magic, cpu, subtype, filetype) == (0xFEEDFACF, 0x0100000C, 0, 6),
            f"{name}: expected a thin arm64 MH_DYLIB")
    offset, end = 32, 32 + sizeofcmds
    require(end <= len(data), f"{name}: truncated load commands")
    install_names = []
    found_version = False
    for _ in range(ncmds):
        require(offset + 8 <= end, f"{name}: truncated load-command header")
        cmd, size = struct.unpack_from("<2I", data, offset)
        require(size >= 8 and offset + size <= end, f"{name}: invalid load command")
        if cmd == 0xD:  # LC_ID_DYLIB
            require(size >= 24, f"{name}: invalid LC_ID_DYLIB")
            string_offset = struct.unpack_from("<I", data, offset + 8)[0]
            require(24 <= string_offset < size, f"{name}: invalid install-name offset")
            field = data[offset + string_offset:offset + size]
            require(b"\x00" in field, f"{name}: unterminated install name")
            install_names.append(field.split(b"\x00", 1)[0])
        elif cmd == 0x19:  # LC_SEGMENT_64
            require(size >= 72, f"{name}: invalid segment command")
            section_count = struct.unpack_from("<I", data, offset + 64)[0]
            require(72 + section_count * 80 <= size, f"{name}: invalid section table")
            for index in range(section_count):
                section = offset + 72 + index * 80
                section_name = data[section:section + 16].rstrip(b"\x00")
                if section_name == b"__cstring":
                    length = struct.unpack_from("<Q", data, section + 40)[0]
                    start = struct.unpack_from("<I", data, section + 48)[0]
                    require(start <= len(data) and length <= len(data) - start,
                            f"{name}: truncated cstring section")
                    found_version |= version.encode("ascii") in data[start:start + length].split(b"\x00")
        offset += size
    require(offset == end, f"{name}: inconsistent Mach-O load-command table")
    require(install_names == [f"@rpath/{name}".encode("ascii")], f"{name}: incorrect install name")
    require(found_version, f"{name}: expected version {version} not present in cstring section")


def read_pairs(dist, version):
    checksums = {}
    allowed = {f"{name}.dylib" for name in TARGET_BUNDLES} | {"WeTypeTheme-Universal.dylib"}
    for line in (dist / "SHA256.txt").read_text(encoding="utf-8").splitlines():
        match = re.fullmatch(r"([a-fA-F0-9]{64}) [ *]([^\s]+)", line)
        require(match is not None, "Malformed SHA256.txt")
        digest, name = match.groups()
        require(name in allowed and name not in checksums, f"Unexpected or repeated checksum path: {name}")
        checksums[name] = digest.lower()

    pairs = {}
    for stem, bundle in TARGET_BUNDLES.items():
        name = f"{stem}.dylib"
        require(name in checksums, f"Missing SHA256 for {name}")
        data = (dist / name).read_bytes()
        require(sha256(data) == checksums[name], f"{name}: SHA256 mismatch")
        verify_dylib(data, name, version)
        pairs[PREFIX + name] = data
        pairs[PREFIX + f"{stem}.plist"] = plistlib.dumps(
            {"Filter": {"Bundles": [bundle]}}, fmt=plistlib.FMT_XML, sort_keys=False
        )
    return pairs


def tar_gz(files, directories=()):
    # Reproducible and compatible with LCSign's Debian package import.
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode="wb", mtime=0) as zipped:
        with tarfile.open(fileobj=zipped, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for directory in directories:
                member = tarfile.TarInfo(directory)
                member.type = tarfile.DIRTYPE
                member.mode = 0o755
                archive.addfile(member)
            for path, data in files.items():
                member = tarfile.TarInfo(path)
                member.size = len(data)
                member.mode = 0o755 if path.endswith(".dylib") else 0o644
                archive.addfile(member, io.BytesIO(data))
    return buf.getvalue()


def create_ar(entries):
    output = bytearray(b"!<arch>\n")
    for name, data in entries:
        header = f"{name + '/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode("ascii")
        require(len(header) == 60, f"ar member too large or invalid: {name}")
        output.extend(header)
        output.extend(data)
        if len(data) % 2:
            output.extend(b"\n")
    return bytes(output)


def read_ar(raw):
    require(raw.startswith(b"!<arch>\n"), "Invalid DEB signature")
    offset, members = 8, {}
    while offset < len(raw):
        header = raw[offset:offset + 60]
        require(len(header) == 60 and header[58:] == b"`\n", "Invalid DEB member header")
        offset += 60
        name = header[:16].decode("ascii").strip().rstrip("/")
        try:
            size = int(header[48:58])
        except ValueError as exc:
            raise ValueError("Invalid DEB member size") from exc
        require(0 <= size <= len(raw) - offset and name not in members, "Invalid or repeated DEB member")
        members[name] = raw[offset:offset + size]
        if size % 2:
            require(raw[offset + size:offset + size + 1] == b"\n", "Invalid DEB padding")
        offset += size + size % 2
    require(tuple(members) == AR_NAMES, "Unexpected DEB members")
    require(members["debian-binary"] == b"2.0\n", "Invalid Debian package format")
    return members


def verify_tar(raw, files, directories=()):
    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as archive:
        members = archive.getmembers()
        require([member.name for member in members] == [*directories, *files],
                "Unexpected archive paths or ordering")
        directory_set = set(directories)
        for member in members:
            require(member.uid == 0 and member.gid == 0, f"Invalid ownership: {member.name}")
            if member.name in directory_set:
                require(member.isdir() and member.mode == 0o755, f"Invalid directory: {member.name}")
            else:
                require(member.isfile(), f"Unexpected file type: {member.name}")
                require(member.mode == (0o755 if member.name.endswith(".dylib") else 0o644),
                        f"Invalid file permissions: {member.name}")
                require(archive.extractfile(member).read() == files[member.name],
                        f"Data mismatch: {member.name}")


def make_package(dist, version, output):
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) is not None, "Invalid plugin version")
    pairs = read_pairs(dist, version)
    for stem, bundle in TARGET_BUNDLES.items():
        value = plistlib.loads(pairs[PREFIX + f"{stem}.plist"])
        require(value == {"Filter": {"Bundles": [bundle]}}, f"{stem}: invalid LCSign filter")

    control = (
        f"Package: {PACKAGE}\n"
        "Name: WeTypeTheme LCSign Split\n"
        f"Version: {version}\n"
        "Architecture: iphoneos-arm64\n"
        "Maintainer: WeTypeTheme\n"
        "Section: Tweaks\n"
        "Description: LCSign import package; six dedicated dylibs and exact bundle filters "
        "for WeType 4.0.2 (755) and 4.0.4 (759).\n"
    ).encode("ascii")
    control_files = {"./control": control}
    raw = create_ar([
        ("debian-binary", b"2.0\n"),
        ("control.tar.gz", tar_gz(control_files)),
        ("data.tar.gz", tar_gz(pairs, DIRECTORIES)),
    ])
    # Validate the final container, not just the input libraries.
    members = read_ar(raw)
    verify_tar(members["control.tar.gz"], control_files)
    verify_tar(members["data.tar.gz"], pairs, DIRECTORIES)

    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("xb") as stream:
        stream.write(raw)
    require(sha256(output.read_bytes()) == sha256(raw), "Written DEB verification failed")
    print(f"{output.name}: six arm64 dylibs, six exact LCSign filters, SHA256 {sha256(raw)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dist", type=Path, default=Path("dist"),
                        help="Directory containing built dylibs and SHA256.txt")
    parser.add_argument("--version", required=True, help="Plugin version used to build the dylibs")
    parser.add_argument("--output", type=Path, help="Output DEB (default: in --dist)")
    args = parser.parse_args()
    output = args.output or args.dist / f"WeTypeTheme-{args.version}-LCSign-Split.deb"
    try:
        require(output.suffix.lower() == ".deb", "Output must use .deb")
        make_package(args.dist, args.version, output)
    except (OSError, ValueError, struct.error, tarfile.TarError) as exc:
        parser.exit(1, f"package-lcsign: {exc}\n")


if __name__ == "__main__":
    main()
