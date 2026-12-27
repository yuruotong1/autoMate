#!/bin/bash
# Local builds never opt in to signing with a certificate or uploading.
set -euo pipefail
cd "$(dirname "$0")/.."
exec bash mac/release.sh --beta
