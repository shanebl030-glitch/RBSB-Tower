#!/usr/bin/env bash
# Asset licensing gate (docs/ASSET-LICENSING.md): self-test of the checker, then the repository
# check. Every tracked media file needs exactly one inventory record with a matching SHA-256 and
# structured provenance and approval. Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 tools/tests/test_asset_inventory_check.py
python3 tools/asset_inventory_check.py
