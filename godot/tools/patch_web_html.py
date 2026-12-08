#!/usr/bin/env python3
"""Patch Godot's exported index.html so it ships a single WCAG-compliant viewport meta."""
import json
import os
import re
import sys
import tempfile
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: patch_web_html.py <path/to/index.html>", file=sys.stderr)
        return 2
    path = Path(sys.argv[1])
    html = path.read_text(encoding="utf-8")
    desired = '<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">'
    # Replace Godot's default user-scalable=no viewport meta and remove any duplicates.
    pattern = re.compile(r"<meta\s+name=['\"]viewport['\"][^>]*>", re.IGNORECASE)
    matches = list(pattern.finditer(html))
    if not matches:
        print("patch_web_html: no viewport meta tag found", file=sys.stderr)
        return 1
    out = pattern.sub("", html)
    # Re-insert exactly one clean viewport meta right after <meta charset="utf-8">
    out, n = re.subn(
        r'(<meta\s+charset=["\']utf-8["\']\s*/?>)',
        r"\1\n\t\t" + desired,
        out,
        count=1,
        flags=re.IGNORECASE,
    )
    if n != 1:
        print("patch_web_html: could not locate charset meta anchor", file=sys.stderr)
        return 1
    out = re.sub(
        r"#canvas:focus\s*\{\s*outline:\s*none;\s*\}",
        "#canvas:focus {\n\toutline: none;\n\tbox-shadow: inset 0 0 0 1px rgba(255, 122, 26, 0.25);\n}",
        out,
        count=1,
    )
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent))
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(out)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp, path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise
    print(f"patch_web_html: consolidated {len(matches)} viewport meta(s) -> 1 accessible tag in {path.name}")
    manifest_path = path.parent / "index.manifest.json"
    if manifest_path.is_file():
        try:
            mf = json.loads(manifest_path.read_text(encoding="utf-8"))
            mf["name"] = "Kiepie Quad"
            mf["short_name"] = "Kiepie Quad"
            mf["id"] = "/"
            mf["scope"] = "./"
            mf["start_url"] = "./index.html"
            mf["description"] = "Offline-ready 3D quad combat and death race arena"
            icons = mf.get("icons", [])
            if isinstance(icons, list):
                has_maskable = any(isinstance(ic, dict) and ic.get("purpose") == "maskable" for ic in icons)
                for ic in icons:
                    if isinstance(ic, dict) and "purpose" not in ic:
                        ic["purpose"] = "any"
                if not has_maskable and any(isinstance(ic, dict) and ic.get("src") == "index.512x512.png" for ic in icons):
                    icons.append({"sizes": "512x512", "src": "index.512x512.png", "type": "image/png", "purpose": "maskable"})
                mf["icons"] = icons
            manifest_path.write_text(json.dumps(mf, separators=(",", ":")), encoding="utf-8")
            print(f"patch_web_html: enriched {manifest_path.name} for offline PWA install")
        except Exception as exc:
            print(f"patch_web_html: could not enrich {manifest_path.name}: {exc}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
