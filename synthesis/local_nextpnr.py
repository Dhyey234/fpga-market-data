"""Relocate the default external chip database path in the local Ubuntu binary."""
from pathlib import Path

root = Path(".tools")
source = root / "root/usr/bin/nextpnr-ecp5"
destination = root / "nextpnr-ecp5"
database = root / "chipdb"
if not database.is_symlink():
    database.symlink_to("root/usr/share/nextpnr", target_is_directory=True)
old = b"/usr/share/nextpnr/"
new = b"./.tools/chipdb/".ljust(len(old), b"/")
binary = source.read_bytes()
if binary.count(old) != 1:
    raise SystemExit(f"Unexpected database path in {source}; supply nextpnr-ecp5 in PATH")
destination.write_bytes(binary.replace(old, new))
destination.chmod(0o755)
