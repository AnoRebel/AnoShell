#!/bin/bash
# An image for the search card (services/ScreenSearch.qml), then its text.
#   read-image.sh clipboard <dir>     the copied image or file → its path; "text" when it's text
#   read-image.sh link <dir> <url>    the image at a link → its path; "page" when it isn't one
#   read-image.sh text <file> <langs> the text in it
# Exit 3: nothing usable; 127: tesseract is missing.
set -u
umask 077
new() { mkdir -p -m 700 -- "$1" && mktemp "$1/search-XXXXXX"; }
is_image() { [[ "$(file -b --mime-type -- "$1" 2>/dev/null)" == image/* ]]; }
case "${1:-}" in
clipboard)
    types=$(wl-paste --list-types 2>/dev/null) || exit 3
    for t in image/png image/jpeg image/webp image/tiff image/bmp image/gif; do
        grep -qxF "$t" <<<"$types" || continue
        out=$(new "$2") || exit 3
        wl-paste --type "$t" >"$out" 2>/dev/null && is_image "$out" && { printf '%s' "$out"; exit 0; }
        rm -f -- "$out"
    done
    if grep -qxF text/uri-list <<<"$types"; then
        wl-paste --type text/uri-list 2>/dev/null | tr -d '\r' | grep -v '^#' | head -n1 | tr -d '\n'; exit 0
    fi
    printf text ;;
link)
    [[ "$3" =~ ^https?:// ]] || exit 3
    out=$(new "$2") || exit 3
    if curl -sfL --proto '=http,https' --proto-redir '=http,https' --max-time 15 --max-filesize 20000000 -A "Mozilla/5.0" -o "$out" -- "$3" && is_image "$out"; then
        printf '%s' "$out"
    else rm -f -- "$out"; printf page; fi ;;
text)
    command -v tesseract >/dev/null || exit 127
    is_image "$2" || exit 3
    # One thread: on a busy machine its threads wait on each other for seconds.
    OMP_THREAD_LIMIT=1 exec tesseract "$2" - -l "$3" ;;
*) exit 2 ;;
esac
