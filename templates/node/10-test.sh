#!/bin/bash
# Install dependencies and run the tests, in a clean Node.js container.
# localci.image: docker.io/library/node:22-bookworm
if [ -f package-lock.json ]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund; fi
npm test
