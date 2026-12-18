"""Locate current corpus ZIP downloads by their public archive entry names."""
import argparse
from pathlib import Path
import struct

PREFIXES = ("train2017/", "val2017/", "clipart/", "quickdraw/", "sketch/")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    for path in args.directory.glob("*.crdownload"):
        with path.open("rb") as stream:
            header = stream.read(30)
            if len(header) < 30 or header[:4] != b"PK\x03\x04":
                continue
            fields = struct.unpack("<4s5H3L2H", header)
            name = stream.read(fields[-2]).decode("utf-8", errors="replace")
            if not name.startswith(PREFIXES):
                continue
            stream.seek(0, 2)
            print(f"{path}\t{name}\t{stream.tell()}\tflags={fields[2]}", flush=True)


if __name__ == "__main__":
    main()
