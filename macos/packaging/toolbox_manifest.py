"""构建拾用安装清单；下载地址由 GitHub Release 的资产列表解析。"""
import hashlib
import json
import pathlib
import re
import sys

asset, version, arch = sys.argv[1:]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or arch not in ("arm64", "x64"):
    raise SystemExit("Invalid version or architecture")
asset = pathlib.Path(asset)
manifest = {
    "schemaVersion": 1, "id": "net-split", "version": version,
    "platform": "macos", "arch": arch, "asset": asset.name,
    "sha256": hashlib.sha256(asset.read_bytes()).hexdigest(),
    "bundleId": "com.weiyuhang.netsplit", "appBundle": "NetSplit.app",
    "executable": "NetSplit", "lifecycleVersion": 1,
}
(asset.parent / f"shiyong-macos-{arch}.json").write_text(json.dumps(manifest, indent=2) + "\n")
