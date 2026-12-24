#!/usr/bin/env python3
import argparse
import json
import os
from datetime import date


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--index", required=True, help="base index.json")
    ap.add_argument("--ipa", required=True, help="the .ipa file")
    ap.add_argument("--version", required=True)
    ap.add_argument("--download-url", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument(
        "--single",
        action="store_true",
        help="keep only this version in the source (for nightly)",
    )
    args = ap.parse_args()

    with open(args.index, encoding="utf-8") as f:
        data = json.load(f)

    size = os.path.getsize(args.ipa)
    app = data["apps"][0]
    versions = app.get("versions", [])
    template = versions[0] if versions else {}
    entry = {
        "version": args.version,
        "date": date.today().isoformat(),
        "localizedDescription": template.get(
            "localizedDescription", app.get("localizedDescription", "")
        ),
        "downloadURL": args.download_url,
        "size": size,
        "minOSVersion": template.get("minOSVersion", "26"),
    }

    if args.single:
        versions = [entry]
    else:
        versions = [v for v in versions if v.get("version") != args.version]
        versions.insert(0, entry)
    app["versions"] = versions

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
