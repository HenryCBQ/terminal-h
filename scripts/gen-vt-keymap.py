import pathlib
import re
import sys

source = pathlib.Path(sys.argv[1])
output = pathlib.Path(sys.argv[2])
zig = (source / "src/input/keycodes.zig").read_text()
header = (source / "include/ghostty/vt/key/event.h").read_text()

code_to_enum = dict(re.findall(r'\.\{ "(\w+)", \.(\w+) \}', zig))
mac_to_code = {}
for mac, code in re.findall(r'\.\{ 0x\w+, 0x\w+, 0x\w+, 0x\w+, (0x\w+), "(\w+)" \}', zig):
    value = int(mac, 16)
    if value != 0xFFFF and code in code_to_enum:
        mac_to_code.setdefault(value, code)
known = set(re.findall(r"(GHOSTTY_KEY_[A-Z0-9_]+) = ", header))

rows = []
for mac in sorted(mac_to_code):
    name = "GHOSTTY_KEY_" + code_to_enum[mac_to_code[mac]].upper()
    if name not in known:
        name = name.replace("GHOSTTY_KEY_KEY_", "GHOSTTY_KEY_")
    if name in known:
        rows.append(f"        0x{mac:02X}: {name},")

output.write_text(
    "internal import GhosttyVt\n\n"
    "enum VTKeymap {\n"
    "    static let macKeyCodes: [UInt16: GhosttyKey] = [\n"
    + "\n".join(rows)
    + "\n    ]\n}\n"
)
print(f"{len(rows)} keys")
