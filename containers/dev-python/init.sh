#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.

set -euo pipefail

echo "========================================"
echo " Python Dev Environment Initialization"
echo "========================================"

echo "Upgrading pip, setuptools, wheel..."
python3.14 -m pip install --upgrade pip setuptools wheel

echo "Installing pipx..."
python3.14 -m pip install --user pipx
python3.14 -m pipx ensurepath

install_pipx_tool() {
    local pkg="$1"
    if python3.14 -m pipx list --short | awk '{print $1}' | grep -qx "$pkg"; then
        echo "$pkg already installed."
        return 0
    fi
    echo "Installing $pkg ..."
    python3.14 -m pipx install "$pkg"
}

echo "Installing common Python CLI tools..."
install_pipx_tool black
install_pipx_tool ruff
install_pipx_tool pyright


echo ""
echo "========================================"
echo " Python dev environment ready."
echo "----------------------------------------"
echo " - Python: $(python3.14 --version)"
echo " - pipx tools installed: black, ruff, pyright"
echo " - venv available via: python3.14 -m venv .venv"
echo "========================================"
