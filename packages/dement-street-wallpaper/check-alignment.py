import struct
import sys
import zipfile

with open(sys.argv[1], "rb") as file:
    entry = zipfile.ZipFile(file).getinfo("resources.arsc")
    file.seek(entry.header_offset + 26)
    name, extra = struct.unpack("<HH", file.read(4))
start = entry.header_offset + 30 + name + extra
if entry.compress_type != zipfile.ZIP_STORED or start % 4:
    sys.exit(f"resources.arsc: compression {entry.compress_type}, starts at byte {start}")
