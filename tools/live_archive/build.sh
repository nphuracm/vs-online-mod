#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
go test .
GOOS=windows GOARCH=amd64 CGO_ENABLED=1 CC=x86_64-w64-mingw32-gcc \
  go build -trimpath -buildmode=c-shared -ldflags="-s -w" -o ../../raw/vsol_archive.dll .
rm -f ../../raw/vsol_archive.h
