# Changelog

All notable changes to this repository are documented here.

## 2026-12-02

### Added
- `system_fixes/apply_ipfire_patch/`: `apply_ipfire_patch.sh` 1.1.0 applies one official IPFire patch (a git.ipfire.org
  commit link from a bug report, or a patch file) to one file that you name with `-t`.
  - It proves the file is the exact original the patch was made for by comparing git's hash of the file with the hash line
    of the patch (already applied / fits / does not fit), shows the plan and asks you to type `yes`, backs the file up as
    `<file>.back.<date-time>.core<NNN>`, applies the patch to a copy, checks the copy, replaces the file in one move and
    checks again. Any failure after the backup puts the file back.
  - `-f` (`--other-version`) allows a file that is another release of the same file, only if the patch applies cleanly
    with no fuzz and is not in the file yet. It shows a warning, always asks for a typed `yes` on a terminal (`-y` does not
    skip it) and proves the result by reversing the patch.
  - Refuses patches for more than one file, new, deleted, renamed or binary files.
  - Options: `-p -t -f -y -D -d -v -h`. Test: `test_apply_ipfire_patch.sh` (66 checks).
  - Tried on Core Update 206 with the fix for bug 14810: before the patch `lib.pl` fails to load, after it loads.
- `LICENSE` (MIT).
