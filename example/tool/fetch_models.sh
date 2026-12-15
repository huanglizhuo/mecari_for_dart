#!/bin/bash
# Populates example/assets/models/ with the mecari models.
#
# Delegates to the repository root tool/download_models.sh, which downloads
# from the upstream `models-20261212` release, skips files that are already
# present with a matching SHA-256, and verifies every file afterwards. (A
# plain copy from .cache/models would be faster when that cache exists, but
# the download script is the single source of truth for verification and also
# works on a fresh clone.)

set -euo pipefail
cd "$(dirname "$0")/.."

exec ../tool/download_models.sh assets/models
