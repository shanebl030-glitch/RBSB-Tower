#!/usr/bin/env bash
# Removes the program's caches/logs (./profile, ./logs). Keeps results/. To remove everything, delete the whole folder.
# Created By Shane BlackbuRn
cd "$(dirname "$0")" && rm -rf ./profile ./logs && echo "Removed profile/ and logs/. results/ kept."
