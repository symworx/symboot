#!/usr/bin/env bash
# Copyright (c) 2026, Nathaniel T. Berry
# Licensed under the Apache License, Version 2.0.
#
# Bump a version in this repo.
#
# Crate mode (no pin name). Source of truth is Cargo.toml [package] version.
#   ./scripts/bump-version.sh minor            # 0.1.0 → 0.2.0
#   ./scripts/bump-version.sh patch
#   ./scripts/bump-version.sh major
#   ./scripts/bump-version.sh set 0.2.0
#   ./scripts/bump-version.sh minor --changelog
# Updates Cargo.toml, the symboot entry in Cargo.lock, and the
# version field in CITATION.cff. date-released in that file is set
# by hand on the release. With --changelog, ## [Unreleased] becomes
# ## [X.Y.Z] and a new Unreleased heading is left above it.
#
# Image pin mode (name required). Does not change Cargo.toml.
# Source of truth is the pin in the Containerfile. README tables mirror it.
#   1. The Containerfile pin (ARG NAME= or package==)
#   2. README.md row `| Piece | `version` |`
#   3. The same version in containers/README.md, when that page quotes it
#   4. Optional CHANGELOG.md stub (--changelog), when that file exists
#
#   ./scripts/bump-version.sh                          # show every pin
#   ./scripts/bump-version.sh show sjmp
#   ./scripts/bump-version.sh sjmp patch               # 0.3.0 → 0.3.1
#   ./scripts/bump-version.sh sjmp minor
#   ./scripts/bump-version.sh set quarto 1.10.19
#   ./scripts/bump-version.sh quarto set 1.10.19-rc.1
#   ./scripts/bump-version.sh sjmp sync
#   ./scripts/bump-version.sh sjmp patch --dry-run
#   ./scripts/bump-version.sh dbt-core patch --changelog --yes
#
# Pins: sjmp, symkit, symcourse, symproject, quarto, platformio,
#       dbt-core, dbt-postgres, dbt-bigquery, dbt-snowflake, ollama,
#       ollama-rocm, ollama-cuda.
#
# Safe workflow:
#   1. On worx: ./scripts/bump-version.sh minor --dry-run
#   2. ./scripts/bump-version.sh minor --changelog
#   3. Commit, then tag vX.Y.Z and push the tag
#   Image pins stay separate: ./scripts/bump-version.sh sjmp patch

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DRY_RUN=0
DO_CHANGELOG=0
ASSUME_YES=0
ACTION=""
PACKAGE=""
EXPLICIT=""

# id|readme column|source file|kind|token|containers/README needle kind
# kind=arg  → ARG token=version
# kind=eq   → token==version
# needle=pair → `id` `version` ; needle=word → Column `version`
PINS=(
  "sjmp|sjmp|containers/systools/Containerfile|arg|SJMP_VERSION|pair"
  "symkit|symkit|containers/systools/Containerfile|arg|SYMKIT_VERSION|pair"
  "symcourse|symcourse|containers/systools/Containerfile|arg|SYMCOURSE_VERSION|pair"
  "symproject|symproject|containers/systools/Containerfile|arg|SYMPROJECT_VERSION|pair"
  "quarto|Quarto|containers/dev-quarto/Containerfile|arg|QUARTO_VERSION|word"
  "platformio|PlatformIO|containers/dev-c/Containerfile|eq|platformio|word"
  "dbt-core|dbt-core|containers/dev-dbt/Containerfile|eq|dbt-core|"
  "dbt-postgres|dbt-postgres|containers/dev-dbt/Containerfile|eq|dbt-postgres|"
  "dbt-bigquery|dbt-bigquery|containers/dev-dbt/Containerfile|eq|dbt-bigquery|"
  "dbt-snowflake|dbt-snowflake|containers/dev-dbt/Containerfile|eq|dbt-snowflake|"
  "ollama|Ollama Vulkan|containers/infer-vulkan/Containerfile|arg|OLLAMA_VERSION|word"
  "ollama-rocm|Ollama ROCm|containers/infer-rocm/Containerfile|arg|OLLAMA_ROCM_VERSION|word"
  "ollama-cuda|Ollama CUDA|containers/infer-cuda/Containerfile|arg|OLLAMA_CUDA_VERSION|word"
)

usage() {
  sed -n '4,42p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage 0 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --changelog) DO_CHANGELOG=1; shift ;;
    -y|--yes) ASSUME_YES=1; shift ;;
    show|current|check) ACTION="show"; shift ;;
    sync) ACTION="sync"; shift ;;
    patch|minor|major) ACTION="$1"; shift ;;
    set) ACTION="set"; shift ;;
    *)
      if [[ "$ACTION" == "set" && -z "$EXPLICIT" && "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+ ]]; then
        EXPLICIT="$1"
        shift
        continue
      fi
      if [[ "$ACTION" == "set" && -n "$PACKAGE" && -z "$EXPLICIT" ]]; then
        EXPLICIT="$1"
        shift
        continue
      fi
      if [[ -z "$PACKAGE" ]]; then
        PACKAGE="$1"
        shift
        continue
      fi
      echo "error: unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

ACTION="${ACTION:-show}"

is_valid_version() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$ ]]
}

base_version() {
  local v="$1"
  v="${v%%-*}"
  v="${v%%+*}"
  printf '%s\n' "$v"
}

bump_semver() {
  local kind="$1" current="$2"
  local base major minor patch
  base="$(base_version "$current")"
  IFS=. read -r major minor patch <<<"$base"
  case "$kind" in
    major) echo "$((major + 1)).0.0" ;;
    minor) echo "${major}.$((minor + 1)).0" ;;
    patch) echo "${major}.${minor}.$((patch + 1))" ;;
    *) echo "error: bad bump kind: $kind" >&2; exit 1 ;;
  esac
}

cmp_base_versions() {
  local a b am an ap bm bn bp
  a="$(base_version "$1")"
  b="$(base_version "$2")"
  IFS=. read -r am an ap <<<"$a"
  IFS=. read -r bm bn bp <<<"$b"
  if (( am < bm )); then echo -1; return; fi
  if (( am > bm )); then echo 1; return; fi
  if (( an < bn )); then echo -1; return; fi
  if (( an > bn )); then echo 1; return; fi
  if (( ap < bp )); then echo -1; return; fi
  if (( ap > bp )); then echo 1; return; fi
  echo 0
}

confirm_or_abort() {
  local prompt="$1" reply
  if [[ "$ASSUME_YES" -eq 1 || "$DRY_RUN" -eq 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    echo "error: non-interactive shell; re-run with --yes to confirm" >&2
    exit 1
  fi
  read -r -p "${prompt} [y/N] " reply
  case "$reply" in
    y|Y|yes|YES) return 0 ;;
    *) echo "Aborted."; exit 1 ;;
  esac
}

pin_row() {
  local id="$1" row
  for row in "${PINS[@]}"; do
    if [[ "${row%%|*}" == "$id" ]]; then
      printf '%s\n' "$row"
      return 0
    fi
  done
  return 1
}

pin_ids() {
  local row
  for row in "${PINS[@]}"; do
    printf '%s\n' "${row%%|*}"
  done
}

read_pin() {
  local file="$1" kind="$2" token="$3"
  if [[ "$kind" == "arg" ]]; then
    awk -v token="$token" '
      $0 ~ "^ARG[[:space:]]+" token "=" {
        sub(/^[^=]*=/, "")
        print
        exit
      }
    ' "$file"
  else
    awk -v token="$token" '
      {
        key = token "=="
        i = index($0, key)
        if (i == 0) next
        rest = substr($0, i + length(key))
        if (match(rest, /^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.+]+)?/)) {
          print substr(rest, RSTART, RLENGTH)
          exit
        }
      }
    ' "$file"
  fi
}

literal_replace() {
  local file="$1" from="$2" to="$3" need="${4:-}" tmp
  [[ -f "$file" ]] || return 0
  tmp="$(mktemp)"
  awk -v from="$from" -v to="$to" -v need="$need" '
    function repl(s, a, b,    i, out) {
      out = ""
      while ((i = index(s, a)) > 0) {
        out = out substr(s, 1, i - 1) b
        s = substr(s, i + length(a))
      }
      return out s
    }
    {
      if (from != "" && (need == "" || index($0, need) > 0)) $0 = repl($0, from, to)
      print
    }
  ' "$file" >"$tmp"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    rm -f "$tmp"
    return 0
  fi
  mv "$tmp" "$file"
}

line_has() {
  local file="$1" text="$2"
  grep -F "$text" "$file" >/dev/null
}

readme_cell() {
  printf '| %s | `%s` |' "$1" "$2"
}

extra_cell() {
  local kind="$1" label="$2" ver="$3"
  if [[ "$kind" == "pair" ]]; then
    printf '`%s` `%s`' "$label" "$ver"
  elif [[ "$kind" == "word" ]]; then
    printf '%s `%s`' "$label" "$ver"
  fi
}

report_one() {
  local id="$1" row display file kind token extra ver cell ok=1
  row="$(pin_row "$id")"
  IFS='|' read -r _ display file kind token extra <<<"$row"
  ver="$(read_pin "$file" "$kind" "$token")"
  printf '  %-16s  %-12s  ' "$id" "${ver:--}"
  if [[ -z "$ver" ]]; then
    echo "MISSING ${file}"
    return 1
  fi
  cell="$(readme_cell "$display" "$ver")"
  if line_has README.md "$cell"; then
    printf '%-8s' "readme"
  else
    printf '%-8s' "README"
    ok=0
  fi
  if [[ -n "$extra" ]]; then
    cell="$(extra_cell "$extra" "$id" "$ver")"
    if [[ "$extra" == "word" ]]; then
      cell="$(extra_cell "$extra" "$display" "$ver")"
    fi
    if line_has containers/README.md "$cell"; then
      printf '%s\n' "containers"
    else
      printf '%s\n' "CONTAINERS"
      ok=0
    fi
  else
    printf '%s\n' "-"
  fi
  return $((1 - ok))
}

report_all() {
  local id ok=1
  echo "  pin               version       docs"
  echo "  ----------------  ------------  --------------------"
  while IFS= read -r id; do
    report_one "$id" || ok=0
  done < <(pin_ids)
  return $((1 - ok))
}

maybe_stub_changelog() {
  local new="$1"
  if [[ ! -f CHANGELOG.md ]]; then
    echo "CHANGELOG.md: missing; skip stub"
    return 0
  fi
  if grep -Eq "^## \[${new}\]" CHANGELOG.md; then
    echo "CHANGELOG.md already has ## [${new}]"
    return 0
  fi
  local date stub tmp
  date="$(date +%Y-%m-%d)"
  stub="$(printf '## [%s] - %s\n\n### Added\n\n- \n\n### Changed\n\n- \n\n### Notes\n\n- \n' "$new" "$date")"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "--- dry-run: would prepend CHANGELOG stub for [${new}] ---"
    printf '%s\n' "$stub"
    return 0
  fi
  tmp="$(mktemp)"
  awk -v stub="$stub" '
    BEGIN { inserted=0 }
    /^## \[/ && !inserted { print stub; inserted=1 }
    { print }
    END { if (!inserted) { print ""; print stub } }
  ' CHANGELOG.md >"$tmp"
  mv "$tmp" CHANGELOG.md
  echo "CHANGELOG.md: added stub section ## [${new}] - ${date}"
}

apply_pin() {
  local id="$1" old="$2" new="$3" row display file kind token extra
  local from to
  row="$(pin_row "$id")"
  IFS='|' read -r _ display file kind token extra <<<"$row"
  if [[ "$kind" == "arg" ]]; then
    from="${token}=${old}"
    to="${token}=${new}"
  else
    from="${token}==${old}"
    to="${token}==${new}"
  fi
  literal_replace "$file" "$from" "$to" "$token"
  literal_replace README.md "$(readme_cell "$display" "$old")" "$(readme_cell "$display" "$new")" "$display"
  if [[ "$extra" == "pair" ]]; then
    literal_replace containers/README.md "$(extra_cell pair "$id" "$old")" "$(extra_cell pair "$id" "$new")" "$id"
  elif [[ "$extra" == "word" ]]; then
    literal_replace containers/README.md "$(extra_cell word "$display" "$old")" "$(extra_cell word "$display" "$new")" "$display"
  fi
}

read_package_version() {
  awk '
    $0 ~ /^\[package\]/ { in_pkg=1; next }
    in_pkg && $0 ~ /^\[/ { in_pkg=0 }
    in_pkg && $0 ~ /^version/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, RSTART+1, RLENGTH-2)
        exit
      }
    }
  ' Cargo.toml
}

read_cff_version() {
  [[ -f CITATION.cff ]] || return 0
  awk '
    $0 ~ /^version:/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, RSTART + 1, RLENGTH - 2)
        exit
      }
    }
  ' CITATION.cff
}

bump_citation_cff() {
  local new="$1" tmp
  [[ -f CITATION.cff ]] || return 0
  if [[ -z "$(read_cff_version)" ]]; then
    echo "error: CITATION.cff has no version field" >&2
    exit 1
  fi
  tmp="$(mktemp)"
  awk -v new="$new" '
    $0 ~ /^version:/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, 1, RSTART) new substr($0, RSTART + RLENGTH - 1)
        next
      }
    }
    { print }
  ' CITATION.cff >"$tmp"
  mv "$tmp" CITATION.cff
}

read_lock_version() {
  awk '
    $0 ~ /^name = "symboot"$/ { hit=1; next }
    hit && $0 ~ /^version = "/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, RSTART+1, RLENGTH-2)
        exit
      }
    }
    hit && $0 ~ /^\[\[/ { exit }
  ' Cargo.lock
}

bump_cargo_toml() {
  local new="$1" tmp
  tmp="$(mktemp)"
  awk -v new="$new" '
    BEGIN { sec = "" }
    /^\[package\]/ { sec = "pkg"; print; next }
    /^\[/ { sec = ""; print; next }
    sec == "pkg" && /^version[[:space:]]*=/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, 1, RSTART) new substr($0, RSTART + RLENGTH - 1)
        next
      }
    }
    { print }
  ' Cargo.toml >"$tmp"
  mv "$tmp" Cargo.toml
}

bump_cargo_lock() {
  local new="$1" tmp
  [[ -f Cargo.lock ]] || return 0
  tmp="$(mktemp)"
  awk -v new="$new" '
    $0 ~ /^name = "symboot"$/ { hit=1; print; next }
    hit && $0 ~ /^version = "/ {
      if (match($0, /"[^"]+"/)) {
        print substr($0, 1, RSTART) new substr($0, RSTART + RLENGTH - 1)
        hit=0
        next
      }
    }
    hit && $0 ~ /^\[\[/ { hit=0 }
    { print }
  ' Cargo.lock >"$tmp"
  mv "$tmp" Cargo.lock
}

# Move the notes under ## [Unreleased] into ## [version]. Leave a fresh
# Unreleased heading above that section.
retitle_unreleased() {
  local new="$1" date tmp
  date="$(date +%Y-%m-%d)"
  if [[ ! -f CHANGELOG.md ]]; then
    echo "CHANGELOG.md: missing; skip"
    return 0
  fi
  if grep -Eq "^## \[${new}\]" CHANGELOG.md; then
    echo "CHANGELOG.md already has ## [${new}]"
    return 0
  fi
  if ! grep -Eq '^## \[Unreleased\]' CHANGELOG.md; then
    maybe_stub_changelog "$new"
    return 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "--- dry-run: would retitle ## [Unreleased] to ## [${new}] - ${date} ---"
    return 0
  fi
  tmp="$(mktemp)"
  awk -v new="$new" -v date="$date" '
    /^## \[Unreleased\]$/ && !done {
      print
      print ""
      print "## [" new "] - " date
      done=1
      next
    }
    { print }
  ' CHANGELOG.md >"$tmp"
  if grep -Eq '^\[0\.1\.0\]:' "$tmp" && ! grep -Eq "^\[${new}\]:" "$tmp"; then
    awk -v new="$new" '
      /^\[0\.1\.0\]:/ && !linked {
        print "[" new "]: https://github.com/symworx/symboot/releases/tag/v" new
        linked=1
      }
      { print }
    ' "$tmp" >"${tmp}.2"
    mv "${tmp}.2" "$tmp"
  fi
  mv "$tmp" CHANGELOG.md
  echo "CHANGELOG.md: ## [Unreleased] notes are now ## [${new}] - ${date}"
}

bump_crate_version() {
  local current new direction
  current="$(read_package_version)"
  if [[ -z "$current" ]]; then
    echo "error: could not read [package] version from Cargo.toml" >&2
    exit 1
  fi
  if ! is_valid_version "$current"; then
    echo "error: current package version looks invalid: '${current}'" >&2
    exit 1
  fi
  case "$ACTION" in
    patch|minor|major) new="$(bump_semver "$ACTION" "$current")" ;;
    sync) new="$current" ;;
    set)
      new="$EXPLICIT"
      if [[ -z "$new" ]]; then
        echo "error: set requires a version, e.g. set 0.2.0" >&2
        exit 1
      fi
      if ! is_valid_version "$new"; then
        echo "error: invalid version '${new}' (want X.Y.Z or X.Y.Z-prerelease)" >&2
        exit 1
      fi
      ;;
    *)
      echo "error: unhandled action: $ACTION" >&2
      exit 1
      ;;
  esac

  direction="bump"
  if [[ "$new" == "$current" ]]; then
    direction="sync"
  elif [[ "$(cmp_base_versions "$new" "$current")" -lt 0 ]]; then
    direction="downgrade"
  elif [[ "$(cmp_base_versions "$new" "$current")" -eq 0 && "$new" != "$current" ]]; then
    direction="adjust"
  fi

  case "$direction" in
    bump) echo "Bump:      symboot ${current} → ${new}" ;;
    downgrade) echo "Downgrade: symboot ${current} → ${new}" ;;
    adjust) echo "Adjust:    symboot ${current} → ${new}" ;;
    sync) echo "Sync:      symboot lockfile to ${current}" ;;
  esac
  [[ "$DRY_RUN" -eq 1 ]] && echo "(dry-run: no files will be written)"
  echo
  echo "  Cargo.toml [package] ${current} → ${new}"
  if [[ -f Cargo.lock ]]; then
    echo "  Cargo.lock (symboot) $(read_lock_version) → ${new}"
  fi
  if [[ -f CITATION.cff ]]; then
    echo "  CITATION.cff version $(read_cff_version) → ${new}"
  else
    echo "  CITATION.cff missing; skip"
  fi
  echo

  if [[ "$direction" == "downgrade" ]]; then
    cat <<EOF
Note: this only rewrites Cargo.toml, Cargo.lock, and CITATION.cff.
  It does not delete git tags or CHANGELOG history.
  It does not change CITATION.cff date-released.
  Safe if ${current} was never tagged.

EOF
    confirm_or_abort "Proceed with downgrade of symboot to ${new}?"
  fi

  if [[ "$DO_CHANGELOG" -eq 1 && "$direction" != "downgrade" ]]; then
    retitle_unreleased "$new"
  elif [[ "$DO_CHANGELOG" -eq 1 ]]; then
    echo "Skipping --changelog on downgrade."
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Dry-run complete. Re-run without --dry-run to apply."
    exit 0
  fi

  bump_cargo_toml "$new"
  bump_cargo_lock "$new"
  bump_citation_cff "$new"

  echo
  echo "Updated symboot to ${new}."
  echo
  echo "Next steps:"
  echo "  1. Review:  git diff"
  if [[ "$DO_CHANGELOG" -eq 0 && "$direction" != "sync" ]]; then
    echo "  2. Ensure CHANGELOG.md has:  ## [${new}]"
    echo "     (or re-run with --changelog to move ## [Unreleased])"
  elif [[ "$DO_CHANGELOG" -eq 1 ]]; then
    echo "  2. Read the notes now under ## [${new}]"
  fi
  echo "  3. Commit on worx"
  echo "  4. git tag -a v${new} -m v${new} && git push origin v${new}"
  echo "     The Release workflow checks that tag. It does not publish a crate or images."
  echo
  echo "Accidentally too high?  ./scripts/bump-version.sh set <lower> --yes"
}

if [[ "$ACTION" == "show" && -z "$PACKAGE" ]]; then
  echo "Pinned image versions"
  echo
  if report_all; then
    echo
    echo "Containerfile pins match the README tables."
    exit 0
  fi
  echo
  echo "Some sites disagree (./scripts/bump-version.sh <pin> sync)."
  exit 1
fi

if [[ -z "$PACKAGE" ]]; then
  bump_crate_version
  exit 0
fi

ROW="$(pin_row "$PACKAGE" || true)"
if [[ -z "$ROW" ]]; then
  echo "error: unknown pin '${PACKAGE}'" >&2
  echo "known: $(pin_ids | paste -sd ' ' -)" >&2
  exit 1
fi
IFS='|' read -r _ DISPLAY SOURCE KIND TOKEN EXTRA <<<"$ROW"
CURRENT="$(read_pin "$SOURCE" "$KIND" "$TOKEN")"
if [[ -z "$CURRENT" ]] || ! is_valid_version "$CURRENT"; then
  echo "error: pin ${PACKAGE} looks invalid: '${CURRENT}'" >&2
  exit 1
fi

if [[ "$ACTION" == "show" ]]; then
  echo "Pin ${PACKAGE}"
  echo
  if report_one "$PACKAGE"; then
    echo
    echo "Sites match ${CURRENT}."
    exit 0
  fi
  echo
  echo "Some sites disagree (./scripts/bump-version.sh ${PACKAGE} sync)."
  exit 1
fi

case "$ACTION" in
  patch|minor|major) NEW="$(bump_semver "$ACTION" "$CURRENT")" ;;
  sync) NEW="$CURRENT" ;;
  set)
    NEW="$EXPLICIT"
    if [[ -z "$NEW" ]]; then
      echo "error: set requires a version, e.g. set ${PACKAGE} 0.2.0" >&2
      exit 1
    fi
    if ! is_valid_version "$NEW"; then
      echo "error: invalid version '${NEW}' (want X.Y.Z or X.Y.Z-prerelease)" >&2
      exit 1
    fi
    ;;
  *)
    echo "error: unhandled action: $ACTION" >&2
    exit 1
    ;;
esac

DIRECTION="bump"
if [[ "$NEW" == "$CURRENT" ]]; then
  DIRECTION="sync"
elif [[ "$(cmp_base_versions "$NEW" "$CURRENT")" -lt 0 ]]; then
  DIRECTION="downgrade"
elif [[ "$(cmp_base_versions "$NEW" "$CURRENT")" -eq 0 && "$NEW" != "$CURRENT" ]]; then
  DIRECTION="adjust"
fi

case "$DIRECTION" in
  bump) echo "Bump:      ${PACKAGE} ${CURRENT} → ${NEW}" ;;
  downgrade) echo "Downgrade: ${PACKAGE} ${CURRENT} → ${NEW}" ;;
  adjust) echo "Adjust:    ${PACKAGE} ${CURRENT} → ${NEW}" ;;
  sync) echo "Sync:      ${PACKAGE} docs to ${CURRENT}" ;;
esac
[[ "$DRY_RUN" -eq 1 ]] && echo "(dry-run: no files will be written)"
echo
echo "  ${SOURCE} ${TOKEN} ${CURRENT} → ${NEW}"
echo "  README.md | ${DISPLAY} |"
if [[ -n "$EXTRA" ]]; then
  echo "  containers/README.md"
fi

if [[ "$DIRECTION" == "downgrade" ]]; then
  cat <<EOF

Note: this only rewrites the working tree.
  It does not delete git tags or image builds.
  Safe if ${CURRENT} was never tagged.

EOF
  confirm_or_abort "Proceed with downgrade of ${PACKAGE} to ${NEW}?"
fi

if [[ "$DO_CHANGELOG" -eq 1 && "$DIRECTION" != "downgrade" ]]; then
  maybe_stub_changelog "$NEW"
elif [[ "$DO_CHANGELOG" -eq 1 ]]; then
  echo "Skipping --changelog on downgrade."
fi

apply_pin "$PACKAGE" "$CURRENT" "$NEW"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Dry-run complete. Re-run without --dry-run to apply."
  exit 0
fi

echo
echo "Updated. Consistency check:"
echo
if report_one "$PACKAGE"; then
  echo
  echo "${PACKAGE} sites match ${NEW}."
else
  echo
  echo "warning: some sites still disagree; inspect with git diff" >&2
fi
echo
echo "Next steps:"
echo "  1. Review:  git diff"
if [[ "$DIRECTION" == "downgrade" ]]; then
  echo "  2. If you tagged ${CURRENT} locally:  git tag -d v${CURRENT}"
  echo "  3. Commit the corrected version"
elif [[ "$DIRECTION" == "sync" ]]; then
  echo "  2. Commit if the doc drift was unintentional"
else
  echo "  2. Commit and open a pull request against main"
  echo "  3. After merge, rebuild the image that carries ${PACKAGE}"
fi
echo
echo "Accidentally too high?  ./scripts/bump-version.sh set ${PACKAGE} <lower> --yes"
