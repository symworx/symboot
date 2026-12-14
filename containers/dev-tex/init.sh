#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

echo "========================================"
echo " TeX authoring environment"
echo "========================================"

if ! command -v pdflatex >/dev/null 2>&1; then
    echo "error: pdflatex not on PATH" >&2
    exit 1
fi

echo " pdflatex: $(pdflatex --version | head -1)"
echo
echo "Authoring:"
echo "  toolbox enter dev-tex"
echo "  pdflatex document.tex"
echo "========================================"
