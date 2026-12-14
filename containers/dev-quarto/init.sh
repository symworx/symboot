#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

echo "========================================"
echo " Quarto authoring environment"
echo "========================================"

if ! command -v quarto >/dev/null 2>&1; then
    echo "error: quarto not on PATH" >&2
    exit 1
fi

echo " quarto: $(quarto --version)"
echo " git:    $(git --version | head -1)"
echo
echo "Authoring (from a course repo):"
echo "  toolbox enter dev-quarto"
echo "  cd lectures && quarto preview module-01/index.qmd --to revealjs"
echo "  quarto render"
echo "========================================"
