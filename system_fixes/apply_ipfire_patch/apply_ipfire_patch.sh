#!/bin/bash
#################################################################################
# MIT License                                                                   #
#                                                                               #
# Copyright (c) 2026 H&M (https://github.com/horace-michael)                   #
#                                                                               #
# Permission is hereby granted, free of charge, to any person obtaining a copy  #
# of this software and associated documentation files (the "Software"), to deal #
# in the Software without restriction, including without limitation the rights  #
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     #
# copies of the Software, and to permit persons to whom the Software is         #
# furnished to do so, subject to the following conditions:                      #
#                                                                               #
# The above copyright notice and this permission notice shall be included in all#
# copies or substantial portions of the Software.                               #
#                                                                               #
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    #
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      #
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   #
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        #
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, #
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE #
# SOFTWARE.                                                                     #
#################################################################################
#
# apply_ipfire_patch.sh: apply ONE official IPFire patch to ONE file, safely.
#
# Order of work (nothing on the box is touched before step 4):
#   1. get the patch (a git.ipfire.org link, or a patch file)
#   2. read from the patch which blob (git hash) it expects before and after
#   3. hash the file you named with -t and compare: already applied / fits / does not fit
#   4. show the plan, ask "yes"
#   5. back up the file: <file>.back.<date-time>.<core>
#   6. apply the patch to a COPY, check the copy against the expected "after" hash
#   7. replace the file with the verified copy (one atomic move), check it again
#   8. any failure after step 5: the file is put back from the backup
#
# Exit codes: 0 done or already applied, 1 usage error, 2 error, 3 file does not fit
# the patch, 4 declined.

set -uo pipefail

readonly SELF="${0##*/}"
readonly VERSION="1.1.0"
readonly BUILD_DATE="2026-12-02"
readonly AUTHOR="H&M"
readonly LOG_TAG="apply_ipfire_patch"
# Where IPFire keeps the installed core update number (overridable for the tests).
CORE_FILE="${APPLY_PATCH_CORE_FILE:-/opt/pakfire/db/core/mine}"

DEBUG=false
DRY_RUN=false
ASSUME_YES=false
OTHER_VERSION=false   # -f given: a file of another version may be patched (with safeguards)
MODE_OTHER=false      # set only when that really happens in this run
PATCH_SRC=""
TARGET=""

# Work files, removed by cleanup().
PATCH_FILE=""
PATCH_IS_TEMP=false
TMP_COPY=""
BACKUP=""
# Patch facts, filled by parse_patch().
OLD_HASH=""
NEW_HASH=""
PATCH_PATH=""

usage() {
    cat <<EOF
${SELF} ${VERSION} (${BUILD_DATE}) by ${AUTHOR}

Apply ONE official IPFire patch to ONE file, with a backup and a check before and after.

Usage:
  ${SELF} -p PATCH -t FILE [-f] [-y] [-D] [-d]
  ${SELF} -h | -v

Options:
  -p, --patch PATCH   The patch: a git.ipfire.org link (the commit link from the bug report
                      works) or the path of a patch file. Required.
  -t, --target FILE   The file on THIS box that the patch is for, with its full path
                      (for example /var/ipfire/connscheduler/lib.pl). Required.
                      The patch only knows the path inside IPFire's source tree, so you name
                      the real file; the tool proves it is the right one before it changes it.
  -f, --other-version Allow a file that is another release of the same file (its git hash is
                      neither the "before" nor the "after" of the patch). Only if the patch applies
                      cleanly with no fuzz and is not in the file yet. Shows a warning, ALWAYS asks for a
                      typed yes on a terminal (-y does not skip it), and proves the result by reversing
                      the patch on it. Off by default.
  -y, --yes           Do not ask for confirmation (for scripts). Every check still runs.
  -D, --dry-run       Check everything, change nothing (no backup, no patch).
  -d, --debug         Verbose output.
  -v, --version       Show the version and exit.
  -h, --help          Show this help and exit.

How the check works: the patch carries the git hash of the file before and after the change.
The tool hashes your file the way git does and compares:
  - same as "after"   the patch is already applied: nothing is done (exit 0)
  - same as "before"  the file is the exact original: the patch can be applied
  - anything else     the file was changed by hand, or is from another core update: nothing is done (exit 3),
                      unless every change of the patch is already in the file (then: already applied, exit 0)
                      or you used -f (see above)

Backup: <file>.back.<YYYYmmdd-HHMMSS>.core<NNN>, next to the file. To undo: cp -p BACKUP FILE
Only patches for ONE file are accepted. Services that use the file may need a restart.
Exit codes: 0 done or already applied, 1 usage, 2 error, 3 file does not fit, 4 declined.
EOF
}

log()  { echo "${SELF}: $*"; }
dbg()  { "${DEBUG}" && echo "${SELF}: [debug] $*" >&2; return 0; }
# Real changes go to syslog too (no em dash in log text: it turns /var/log/messages binary).
slog() { logger -t "${LOG_TAG}" -- "$*" 2>/dev/null || true; }
die()  { local code="$1"; shift; echo "${SELF}: ERROR: $*" >&2; exit "${code}"; }

cleanup() {
    [[ -n "${TMP_COPY}" ]] && rm -f -- "${TMP_COPY}"
    "${PATCH_IS_TEMP}" && [[ -n "${PATCH_FILE}" ]] && rm -f -- "${PATCH_FILE}"
    return 0
}

# Pseudocode: make a gitweb commit/commitdiff link point at the plain patch text.
normalize_url() {
    local url="$1"
    url="${url/a=commitdiff_plain/a=PLAIN}"
    url="${url/a=commitdiff;/a=PLAIN;}"
    url="${url/a=commit;/a=PLAIN;}"
    url="${url/a=PLAIN/a=commitdiff_plain}"
    printf '%s' "${url}"
}

# Pseudocode: git's blob hash of a file = sha1 of "blob <size>\0" followed by the content.
blob_hash() {
    local file="$1" size
    size="$(wc -c < "${file}")" || return 1
    size="${size//[[:space:]]/}"
    { printf 'blob %s\0' "${size}"; cat -- "${file}"; } | sha1sum | cut -d' ' -f1
}

# Pseudocode: the installed core update, or "coreunknown".
core_tag() {
    local n=""
    [[ -r "${CORE_FILE}" ]] && n="$(tr -dc '0-9' < "${CORE_FILE}")"
    printf 'core%s' "${n:-unknown}"
}

check_tools() {
    local t
    for t in patch sha1sum wc cp mv mktemp date cut tr cat; do
        command -v "${t}" >/dev/null 2>&1 || die 2 "needed tool '${t}' is not installed on this box."
    done
    if [[ "${PATCH_SRC}" =~ ^https?:// ]]; then
        command -v curl >/dev/null 2>&1 || die 2 "needed tool 'curl' is not installed on this box."
    fi
}

# Pseudocode: put the patch text in PATCH_FILE (download it, or use the given file).
get_patch() {
    if [[ "${PATCH_SRC}" =~ ^https:// ]]; then
        local url
        url="$(normalize_url "${PATCH_SRC}")"
        PATCH_FILE="$(mktemp "${TMPDIR:-/tmp}/apply_ipfire_patch.XXXXXX")" || die 2 "cannot create a temporary file."
        PATCH_IS_TEMP=true
        dbg "downloading ${url}"
        curl -fsSL --max-time 60 -o "${PATCH_FILE}" "${url}" || die 2 "download failed: ${url}"
    elif [[ "${PATCH_SRC}" =~ ^http:// ]]; then
        die 1 "plain http is refused; use the https link."
    else
        [[ -f "${PATCH_SRC}" && -r "${PATCH_SRC}" ]] || die 2 "patch file not found or not readable: ${PATCH_SRC}"
        PATCH_FILE="${PATCH_SRC}"
    fi
    [[ -s "${PATCH_FILE}" ]] || die 2 "the patch is empty."
}

# Pseudocode: accept only a plain text patch for exactly one existing file; read its hashes.
parse_patch() {
    local count
    count="$(grep -c '^diff --git ' "${PATCH_FILE}")"
    [[ "${count}" -eq 1 ]] || die 2 "this patch touches ${count} files; only a patch for exactly ONE file is accepted."
    if grep -qE '^(new file mode|deleted file mode|rename from|rename to|GIT binary patch|Binary files )' "${PATCH_FILE}"; then
        die 2 "this patch creates, deletes, renames or changes a binary file; only a plain edit of one file is accepted."
    fi
    grep -q '^@@ ' "${PATCH_FILE}" || die 2 "no change hunk found: this is not a patch."
    local idx
    idx="$(grep -m1 -E '^index [0-9a-f]+\.\.[0-9a-f]+' "${PATCH_FILE}")" \
        || die 2 "the patch has no 'index' line, so the file cannot be verified. Refusing."
    idx="${idx#index }"
    idx="${idx%% *}"
    OLD_HASH="${idx%%..*}"
    NEW_HASH="${idx##*..}"
    [[ "${#OLD_HASH}" -ge 7 && "${#NEW_HASH}" -ge 7 ]] || die 2 "the hashes in the patch are too short to be a safe check."
    PATCH_PATH="$(grep -m1 '^diff --git ' "${PATCH_FILE}" | sed -E 's#^diff --git a/([^ ]+) b/.*#\1#')"
    dbg "patch for ${PATCH_PATH}: ${OLD_HASH}..${NEW_HASH}"
}

check_target() {
    [[ -n "${TARGET}" ]] || die 1 "-t FILE is required: the full path of the file to patch on this box."
    [[ "${TARGET}" == /* ]] || die 1 "-t needs the FULL path (starting with /): ${TARGET}"
    [[ ! -L "${TARGET}" ]] || die 2 "${TARGET} is a symbolic link; give the real file."
    [[ -f "${TARGET}" && -r "${TARGET}" ]] || die 2 "target is not a readable regular file: ${TARGET}"
    if ! "${DRY_RUN}"; then
        [[ -w "${TARGET}" && -w "${TARGET%/*}" ]] \
            || die 2 "no write permission on ${TARGET} or its folder (run as root)."
    fi
}

# Pseudocode: does the patch apply cleanly (forward), and is it already in the file (reverse)?
patch_fits() { patch --dry-run -s -F 0 --no-backup-if-mismatch -r /dev/null "$1" < "${PATCH_FILE}" >/dev/null 2>&1; }
patch_is_in() { patch --dry-run -R -s -F 0 --no-backup-if-mismatch -r /dev/null "$1" < "${PATCH_FILE}" >/dev/null 2>&1; }

# Pseudocode: print what is about to happen and ask for a typed "yes".
confirm() {
    echo
    echo "  Patch      : ${PATCH_SRC}"
    echo "  Changes    : ${PATCH_PATH} (in IPFire's source tree)"
    echo "  File       : ${TARGET}"
    echo "  Core update: $(core_tag)"
    echo "  Backup     : ${BACKUP}"
    echo
    if "${MODE_OTHER}"; then
        echo "  WARNING: this file is NOT the version the patch was made for (-f). The changed lines fit,"
        echo "  but the rest of the file is different from what the patch's authors saw."
        echo
        [[ -t 0 ]] || die 1 "this needs a typed yes on a terminal; -y does not apply with -f."
    elif "${ASSUME_YES}"; then
        return 0
    else
        [[ -t 0 ]] || die 1 "no terminal to ask on; use -y to confirm in advance."
    fi
    local answer
    read -r -p "Apply this patch to ${TARGET}? Type yes to continue: " answer
    [[ "${answer}" == "yes" ]] || { log "declined, nothing was changed."; exit 4; }
}

restore_backup() {
    if cp -p -- "${BACKUP}" "${TARGET}"; then
        slog "restored ${TARGET} from ${BACKUP}"
        log "the file was put back from the backup: ${BACKUP}"
    else
        echo "${SELF}: ERROR: could not restore ${TARGET}. Restore by hand: cp -p ${BACKUP} ${TARGET}" >&2
    fi
}

# Pseudocode: a failure before the swap: the file was never changed, so the backup is not needed.
abort_unchanged() {
    [[ -n "${BACKUP}" ]] && rm -f -- "${BACKUP}"
    die 2 "$* ${TARGET} was NOT changed."
}

# Pseudocode: backup, patch a copy, verify the copy, swap it in atomically, verify again.
apply() {
    local now
    now="$(date +%Y%m%d-%H%M%S)"
    BACKUP="${TARGET}.back.${now}.$(core_tag)"

    confirm

    cp -p -- "${TARGET}" "${BACKUP}" || die 2 "cannot write the backup ${BACKUP}; nothing was changed."
    slog "backup of ${TARGET} written to ${BACKUP}"
    log "backup written: ${BACKUP}"

    TMP_COPY="$(mktemp "${TARGET}.patching.XXXXXX")" || abort_unchanged "cannot create a work copy next to ${TARGET}."
    cp -p -- "${TARGET}" "${TMP_COPY}" || abort_unchanged "cannot copy ${TARGET}."

    if ! patch -s -F 0 --no-backup-if-mismatch -r /dev/null "${TMP_COPY}" < "${PATCH_FILE}"; then
        abort_unchanged "the patch did not apply cleanly to the work copy."
    fi
    local copy_hash
    if "${MODE_OTHER}"; then
        # another release of the file: no "after" hash to compare, so prove the patch is in the copy.
        patch_is_in "${TMP_COPY}" || abort_unchanged "the patched copy does not contain the patch (reverse check failed)."
        dbg "work copy verified by the reverse check"
    else
        copy_hash="$(blob_hash "${TMP_COPY}")"
        if [[ "${copy_hash}" != "${NEW_HASH}"* ]]; then
            abort_unchanged "the patched copy does not match the expected result (${copy_hash} vs ${NEW_HASH})."
        fi
        dbg "work copy verified: ${copy_hash}"
    fi

    mv -f -- "${TMP_COPY}" "${TARGET}" || abort_unchanged "could not move the patched copy into place."
    TMP_COPY=""

    local final_hash
    final_hash="$(blob_hash "${TARGET}")"
    if "${MODE_OTHER}"; then
        if ! patch_is_in "${TARGET}"; then
            echo "${SELF}: ERROR: the patch is not in the file after the move. Restoring." >&2
            restore_backup
            exit 2
        fi
        slog "patch ${PATCH_PATH} applied to ${TARGET} with -f (file was another version, now ${final_hash})"
        log "DONE: ${TARGET} is patched; the patch's changes are proven present (git hash ${final_hash})."
    else
        if [[ "${final_hash}" != "${NEW_HASH}"* ]]; then
            echo "${SELF}: ERROR: the file does not match after the move (${final_hash}). Restoring." >&2
            restore_backup
            exit 2
        fi
        slog "patch ${PATCH_PATH} applied to ${TARGET} (${OLD_HASH}..${NEW_HASH})"
        log "DONE: ${TARGET} is patched and verified (git hash ${final_hash})."
    fi
    log "To undo: cp -p ${BACKUP} ${TARGET}"
    log "Restart the service that uses this file if it keeps the old version in memory."
}

main() {
    local arg
    while [[ $# -gt 0 ]]; do
        arg="$1"
        case "${arg}" in
            -h|--help)    usage; exit 0 ;;
            -v|--version) echo "${SELF} ${VERSION} (${BUILD_DATE})"; exit 0 ;;
            -d|--debug)   DEBUG=true; shift ;;
            -D|--dry-run) DRY_RUN=true; shift ;;
            -y|--yes)     ASSUME_YES=true; shift ;;
            -f|--other-version) OTHER_VERSION=true; shift ;;
            -p|--patch)   [[ $# -ge 2 ]] || die 1 "${arg} needs a value."; PATCH_SRC="$2"; shift 2 ;;
            -t|--target)  [[ $# -ge 2 ]] || die 1 "${arg} needs a value."; TARGET="$2"; shift 2 ;;
            *)            usage >&2; die 1 "unknown option: ${arg}" ;;
        esac
    done
    [[ -n "${PATCH_SRC}" ]] || { usage >&2; die 1 "-p PATCH is required."; }

    trap cleanup EXIT
    trap 'exit 130' INT TERM

    check_tools
    check_target
    get_patch
    parse_patch

    local current
    current="$(blob_hash "${TARGET}")" || die 2 "cannot read ${TARGET}."
    dbg "file hash ${current}"

    if [[ "${current}" == "${NEW_HASH}"* ]]; then
        log "already applied: ${TARGET} already has the result of this patch. Nothing to do."
        exit 0
    fi
    if [[ "${current}" != "${OLD_HASH}"* ]]; then
        if patch_is_in "${TARGET}"; then
            log "already applied: this file is another version than the patch was made for, but every change of the patch is already in it. Nothing to do."
            exit 0
        fi
        if ! "${OTHER_VERSION}"; then
            echo "${SELF}: ${TARGET} does not fit this patch." >&2
            echo "  The patch expects the original file (git hash ${OLD_HASH}) but this file is ${current}." >&2
            echo "  Either it was changed by hand, or it belongs to another core update, or it is not the file this patch is for." >&2
            echo "  If it is just another release of the same file, -f lets the tool try (with a warning and a typed yes)." >&2
            echo "  Nothing was changed." >&2
            exit 3
        fi
        if ! patch_fits "${TARGET}"; then
            echo "${SELF}: ${TARGET} is another version and the patch does NOT apply cleanly to it, even with -f." >&2
            echo "  Nothing was changed." >&2
            exit 3
        fi
        MODE_OTHER=true
        log "WARNING: ${TARGET} is another version than the patch was made for (hash ${current}, expected ${OLD_HASH}), but the patch applies cleanly (-f)."
    else
        log "the file is the exact original this patch expects (${OLD_HASH}): the patch can be applied."
    fi

    if "${DRY_RUN}"; then
        patch --dry-run -s -F 0 --no-backup-if-mismatch -r /dev/null "${TARGET}" < "${PATCH_FILE}" \
            || die 2 "dry run: the patch would NOT apply cleanly."
        log "DRY RUN: the patch applies cleanly. Would back up to ${TARGET}.back.<date>.$(core_tag) and apply. Nothing was changed."
        exit 0
    fi

    apply
}

# Run only when executed, so the tests can source this file and call single functions.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
