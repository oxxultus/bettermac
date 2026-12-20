"""Collect license text from the exact crates selected by Cargo for macOS."""
import json
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

manifest = Path("Core/Files")
packages = json.loads(subprocess.check_output([
    "cargo", "metadata", "--offline", "--locked", "--manifest-path", str(manifest / "Cargo.toml"),
    "--format-version", "1", "--filter-platform", "aarch64-apple-darwin",
]))["packages"]
licenses = defaultdict(list)
apache = next(Path(p["manifest_path"]).parent / "LICENSE-APACHE" for p in packages if p["name"] == "cpubits")
for package in packages:
    if not package["source"]:
        continue
    folder = Path(package["manifest_path"]).parent
    name = package["name"]
    files = [f for f in folder.iterdir() if f.is_file() and
             f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "UNLICENSE", "NOTICE"))]
    if not files and "Apache-2.0" in package["license"]:
        files = [apache]
    if name == "roman-numerals-rs":
        licenses["https://creativecommons.org/publicdomain/zero/1.0/"].append(f"{name} {package['version']} (CC0-1.0)")
        continue
    if not files:
        files = [manifest / "licenses" / (name + ".txt")]
    if name == "option-ext":
        print(f"option-ext {package['version']} · unmodified source available at https://crates.io/crates/option-ext/{package['version']}")
    for file in sorted(files):
        licenses[file.read_text(errors="replace").strip()].append(f"{name} {package['version']} ({package['license']})")
skia = next(Path(sys.argv[1]).glob("aarch64-apple-darwin/release/build/skia-bindings-*/out/skia/LICENSE_SKIA"))
licenses[skia.read_text().strip()].append("Skia")
for terms, names in licenses.items():
    print(", ".join(names), terms, "", sep="\n\n")
