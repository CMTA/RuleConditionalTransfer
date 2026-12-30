#!/bin/bash
# Replace the repository's relative Markdown links with absolute GitHub links, so
# a PDF generated from the Markdown keeps working links outside the repository.
# Image links stay relative: the PDF renderer reads them from disk.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The file converted when no input file is given, relative to this script.
# doc/script/ -> "../README.md" is doc/README.md; "../../README.md" is the root README.md.
DEFAULT_INPUT="../README.md"

if [ -z "$1" ]; then
    echo "Usage: $0 <release> [input-file] [output-file]"
    echo ""
    echo "<release> is a tag or a GitHub URL naming one; all of these are accepted and"
    echo "normalised to https://github.com/<owner>/<repo>/blob/<ref>:"
    echo "  v1.2.0                                  (repository taken from the origin remote)"
    echo "  https://github.com/<owner>/<repo>/releases/tag/v1.2.0"
    echo "  https://github.com/<owner>/<repo>/tree/v1.2.0"
    echo "  https://github.com/<owner>/<repo>/blob/v1.2.0[/doc]"
    echo ""
    echo "Without input file, $DEFAULT_INPUT (relative to this script) is converted, so the"
    echo "script runs from any directory. The output defaults to README_UPDATE.md beside the"
    echo "input file, so the image links it keeps relative still resolve."
    exit 1
fi

GITHUB_LINK="${1%/}"  # Remove trailing slash if present

# Normalise the base URL to ".../blob/<ref>", the only form under which a file
# path opens the file. A release-page URL is the easy mistake: GitHub ignores
# whatever follows ".../releases/tag/<ref>", so ".../releases/tag/v1.2.0/x.md"
# answers 200 but shows the release page, and every link in the PDF lands there.
if [[ "$GITHUB_LINK" != *://* ]]; then
    ORIGIN=$(git -C "$SCRIPT_DIR" remote get-url origin 2>/dev/null || true)
    ORIGIN="${ORIGIN%.git}"
    ORIGIN="${ORIGIN/#git@github.com:/https://github.com/}"
    if [[ "$ORIGIN" != https://github.com/* ]]; then
        echo "Error: '$GITHUB_LINK' is not a URL and no GitHub origin remote was found to build one." >&2
        exit 1
    fi
    GITHUB_LINK="$ORIGIN/blob/$GITHUB_LINK"
fi
GITHUB_LINK=$(printf '%s\n' "$GITHUB_LINK" | sed -E \
    -e 's#/releases/tag/([^/]+).*$#/blob/\1#' \
    -e 's#/(tree|commit)/#/blob/#')
if [[ "$GITHUB_LINK" != */blob/* ]]; then
    echo "Error: cannot find a ref in '$1'. Pass a tag, or a URL such as .../blob/v1.2.0 or .../releases/tag/v1.2.0." >&2
    exit 1
fi
REF="${GITHUB_LINK#*/blob/}"
REF="${REF%%/*}"
if ! git -C "$SCRIPT_DIR" rev-parse --verify -q "$REF^{commit}" >/dev/null; then
    echo "Warning: '$REF' is not a tag, branch or commit in the local clone; check that it exists on GitHub." >&2
fi

INPUT_FILE="${2:-$SCRIPT_DIR/$DEFAULT_INPUT}"

if [ ! -f "$INPUT_FILE" ]; then
    echo "Error: Input file '$INPUT_FILE' not found"
    exit 1
fi

# The links in the input file are relative to the file, so the base URL has to be
# too. Accept either form -- the repository root (".../blob/<ref>") or the file's
# own directory (".../blob/<ref>/doc") -- and derive whichever half is missing
# from the file's path inside the repository. Passing the root form used to
# rewrite every "./" link one directory too high, silently: doc/README.md's
# "./technical/x.md" became ".../blob/<ref>/technical/x.md", a 404 in the PDF.
INPUT_DIR=$(cd "$(dirname "$INPUT_FILE")" && pwd)
REPO_ROOT=$(git -C "$INPUT_DIR" rev-parse --show-toplevel 2>/dev/null || true)
REL_DIR=""
if [ -n "$REPO_ROOT" ]; then
    REL_DIR="${INPUT_DIR#"$REPO_ROOT"}"
    REL_DIR="${REL_DIR#/}"        # "doc", or "" when the input file is at the root
fi

if [ -n "$REL_DIR" ] && [ "${GITHUB_LINK%/$REL_DIR}" = "$GITHUB_LINK" ]; then
    GITHUB_LINK="$GITHUB_LINK/$REL_DIR"
fi

# Base URL for the parent of the input file's directory, used by Step 0 to
# rewrite "../path" links -- how doc/README.md references repository-root
# siblings such as contracts/ and LICENSE.md. Empty when the input file is
# itself at the root, where "../" points outside the repository.
GITHUB_LINK_PARENT=""
if [ -n "$REL_DIR" ]; then
    GITHUB_LINK_PARENT="${GITHUB_LINK%/*}"
fi

OUTPUT_FILE="${3:-$INPUT_DIR/README_UPDATE.md}"

TMP_FILE=$(mktemp)
cp "$INPUT_FILE" "$TMP_FILE"

# Use a placeholder to avoid sed escaping issues
PLACEHOLDER="__GITHUB_LINK__"
PLACEHOLDER_PARENT="__GITHUB_LINK_PARENT__"

# Three link forms are converted: inline [text](./x), reference-style definitions
# "[label]: ./x" and HTML <a href="./x">. <img src> is left alone: an image renders
# from disk. REFDEF matches the start of a reference-style definition.
REFDEF='^([[:space:]]{0,3}\[[^]]+\]:[[:space:]]*)'

# Step 0: convert parent-relative links (../...) before Step 1, which only
# recognises the "./" form and would leave these relative and dead in the PDF.
if grep -qE '\]\(\.\./[^)]+\)|'"$REFDEF"'\.\./|href=["'"'"']\.\./' "$TMP_FILE"; then
    if [ -z "$GITHUB_LINK_PARENT" ]; then
        echo "Error: '$INPUT_FILE' contains '../' links, which point outside the repository from this location." >&2
        echo "Rewrite them as absolute URLs, or generate the PDF from a file in a subdirectory such as doc/." >&2
        rm -f "$TMP_FILE"
        exit 1
    fi
    sed -i -E "s|\[([^]]+)\]\(\.\./([^)]+)\)|[\1]($PLACEHOLDER_PARENT/\2)|g" "$TMP_FILE"
    sed -i -E "s|$REFDEF\.\./|\1$PLACEHOLDER_PARENT/|" "$TMP_FILE"
    sed -i -E "s#href=([\"'])\.\./#href=\1$PLACEHOLDER_PARENT/#g" "$TMP_FILE"
fi

# Step 1: convert every relative link [text](./...) to the placeholder
sed -i -E "s|\[([^]]+)\]\(\./([^)]+)\)|[\1]($PLACEHOLDER/\2)|g" "$TMP_FILE"
sed -i -E "s|$REFDEF\./|\1$PLACEHOLDER/|" "$TMP_FILE"
sed -i -E "s#href=([\"'])\./#href=\1$PLACEHOLDER/#g" "$TMP_FILE"

# Step 2: restore image links to relative (images render inline in the PDF)
for ext in png jpg jpeg gif svg ico webp bmp tiff; do
    sed -i -E "s|\[([^]]+)\]\($PLACEHOLDER/([^)]+\.$ext)\)|[\1](./\2)|gi" "$TMP_FILE"
    sed -i -E "s|\[([^]]+)\]\($PLACEHOLDER_PARENT/([^)]+\.$ext)\)|[\1](../\2)|gi" "$TMP_FILE"
    sed -i -E "s|$REFDEF$PLACEHOLDER/([^[:space:]]+\.$ext)([[:space:]]\|\$)|\1./\2\3|i" "$TMP_FILE"
    sed -i -E "s|$REFDEF$PLACEHOLDER_PARENT/([^[:space:]]+\.$ext)([[:space:]]\|\$)|\1../\2\3|i" "$TMP_FILE"
done

# Step 3: replace the placeholders with the GitHub links (parent first)
sed -i "s|$PLACEHOLDER_PARENT|$GITHUB_LINK_PARENT|g" "$TMP_FILE"
sed -i "s|$PLACEHOLDER|$GITHUB_LINK|g" "$TMP_FILE"

mv "$TMP_FILE" "$OUTPUT_FILE"

echo "Created '$OUTPUT_FILE' with GitHub links pointing to:"
echo "  $GITHUB_LINK"

# Step 4: warn about links that will not work in the PDF. Fenced code is skipped.
links() {
    local text
    text=$(awk '/^[[:space:]]*```/{code=!code; next} !code' "$OUTPUT_FILE")
    {
        printf '%s\n' "$text" | grep -oE '\]\([^) ]+' | sed 's/^](//'
        printf '%s\n' "$text" | grep -oE "${REFDEF}[^[:space:]]+" | sed -E "s/$REFDEF//"
        printf '%s\n' "$text" | grep -oE "href=[\"'][^\"']+" | sed -E "s/^href=[\"']//"
    } | sort -u
}
SUBMODULES=""
if [ -n "$REPO_ROOT" ] && [ -f "$REPO_ROOT/.gitmodules" ]; then
    SUBMODULES=$(git -C "$REPO_ROOT" config -f .gitmodules --get-regexp '\.path$' | awk '{print $2}' || true)
fi
WARNINGS=0
while IFS= read -r url; do
    target="${url%%#*}"
    if [ "${target#"$GITHUB_LINK"/}" != "$target" ]; then
        local_path="$INPUT_DIR/${target#"$GITHUB_LINK"/}"
        repo_path="${REL_DIR:+$REL_DIR/}${target#"$GITHUB_LINK"/}"
    elif [ -n "$GITHUB_LINK_PARENT" ] && [ "${target#"$GITHUB_LINK_PARENT"/}" != "$target" ]; then
        local_path="$(dirname "$INPUT_DIR")/${target#"$GITHUB_LINK_PARENT"/}"
        repo_path="${target#"$GITHUB_LINK_PARENT"/}"
        if [[ "$REL_DIR" == */* ]]; then repo_path="${REL_DIR%/*}/$repo_path"; fi
    else
        continue
    fi
    # A path inside a submodule exists in a recursive clone, but GitHub does not
    # serve it from this repository: link the upstream repository at the pinned commit.
    repo_path="${repo_path%/}"
    for sm in $SUBMODULES; do
        if [ "$repo_path" = "$sm" ] || [ "${repo_path#"$sm"/}" != "$repo_path" ]; then
            echo "Warning: converted link points into the submodule '$sm', which GitHub does not serve (404): $url" >&2
            WARNINGS=$((WARNINGS + 1))
            continue 2
        fi
    done
    if [ ! -e "$local_path" ]; then
        echo "Warning: converted link has no local target: $url" >&2
        WARNINGS=$((WARNINGS + 1))
    fi
done < <(links | grep -F "${GITHUB_LINK%/*}/" || true)
while IFS= read -r url; do
    echo "Warning: relative link not converted (write it as ./path or ../path): $url" >&2
    WARNINGS=$((WARNINGS + 1))
done < <(links | grep -vE '^(#|[a-zA-Z][a-zA-Z0-9+.-]*:|\./|\.\./)' \
    | grep -viE '\.(png|jpe?g|gif|svg|ico|webp|bmp|tiff)(#.*)?$' || true)
if [ "$WARNINGS" -gt 0 ]; then
    echo "$WARNINGS link warning(s): check the source file before generating the PDF." >&2
fi
