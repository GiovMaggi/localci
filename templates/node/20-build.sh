#!/bin/bash
# Build, and keep the output for later stages (and for you: .localci/runs/latest/artifacts).
# localci.image: docker.io/library/node:22-bookworm
if [ -f package-lock.json ]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund; fi
npm run build --if-present
[ -d dist ] && cp -r dist "$LOCALCI_ARTIFACTS/" || true
