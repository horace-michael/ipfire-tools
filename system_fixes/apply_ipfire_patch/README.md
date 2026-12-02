# apply_ipfire_patch.sh

Apply **one official IPFire patch to one file**, with a backup and a check before and after.

**Use case.** The IPFire team fixes a bug in git, but the fix reaches the installed systems only with a later core
update, weeks or months away. The bug report links to the commit. This tool takes that link, proves that the file on
your box is exactly the one the patch is for, backs it up, applies the patch, and checks the result. You do not need to
know how `patch` works.

Version 1.1.0, MIT licence. Runs on the IPFire box. Needs `patch`, `sha1sum` and (for a link) `curl`.

## Quick start

Example: bug 14810, the connection scheduler fails when run from cron because `lang.pl` is not loaded.
The patch changes `config/cfgroot/connscheduler-lib.pl` in the source tree; on the box that file is
`/var/ipfire/connscheduler/lib.pl`.

```bash
# 1. look first, change nothing (dry run)
./apply_ipfire_patch.sh -D \
  -p 'https://git.ipfire.org/?p=ipfire-2.x.git;a=commit;h=f8753683af0116c6f9c2705bbefe6a6448d3fa31' \
  -t /var/ipfire/connscheduler/lib.pl

# 2. apply it (asks you to type yes)
./apply_ipfire_patch.sh \
  -p 'https://git.ipfire.org/?p=ipfire-2.x.git;a=commit;h=f8753683af0116c6f9c2705bbefe6a6448d3fa31' \
  -t /var/ipfire/connscheduler/lib.pl
```

The commit link from the bug report works as it is; the tool turns it into the plain patch text. You can also pass a
patch file you downloaded yourself: `-p /root/fix.patch`.

## Options

| Short | Long | Meaning |
|---|---|---|
| `-p` | `--patch` | The patch: a `https://git.ipfire.org/...` link or a patch file. Required. |
| `-t` | `--target` | The file **on this box** to patch, full path. Required. |
| `-f` | `--other-version` | Allow a file that is another release of the same file (see below). Off by default. |
| `-y` | `--yes` | Do not ask; every check still runs. Does not apply with `-f`. |
| `-D` | `--dry-run` | Check everything, change nothing. |
| `-d` | `--debug` | Verbose output. |
| `-v` | `--version` | Show the version. |
| `-h` | `--help` | Show the help. |

Exit codes: `0` done or already applied, `1` usage error, `2` error (nothing changed), `3` the file does not fit the
patch, `4` you answered no.

## Why you name the file

A patch only knows the path inside IPFire's source tree (`config/cfgroot/connscheduler-lib.pl`). Where that file ends up
on the box is decided by IPFire's build rules and can differ in name and folder, so you give the real path with `-t`.
The tool does not trust your choice blindly. It proves it.

## How the check works

Every git patch carries a line such as `index 819082a92c..2c5daa51c2`: the git hash of the file **before** and
**after** the change. The tool computes the git hash of your file (`sha1` of `blob <size>`, no git needed) and compares:

| Your file's hash | Meaning | What happens |
|---|---|---|
| equals the **after** hash | the patch is already applied | nothing is done, exit 0 |
| equals the **before** hash | the file is the exact original | the patch can be applied |
| anything else, and every change of the patch is already in the file | another release of the file that already has the fix | nothing is done, exit 0 |
| anything else | changed by hand, from another core update, or the wrong file | nothing is done, exit 3 (see `-f`) |

## `-f`: another release of the same file

IPFire patches are made on the development branch, so the file on a released box can differ from the file the patch was
made against, in lines far from the patch. Example: the patch for bug 14810 was made on a version of
`connscheduler-lib.pl` that Core Update 206 does not have. The patch's own lines still fit.
With `-f` the tool then goes on, but only when **all** of this is true:

1. `patch --dry-run` applies cleanly with no fuzz;
2. the reverse check (`patch -R --dry-run`) fails, so the change is not in the file yet;
3. the plan shows a warning that the file is not the version the patch was made for, and you type `yes` on a terminal
   (`-y` does not skip it; without a terminal it refuses);
4. after the work copy is patched and after the file is replaced, the reverse check must succeed: it proves the
   patch's lines are in the file. (The after-hash cannot be used here, because the rest of the file is different.)

Backup, copy-first, one-move replacement and restore-on-failure are the same as without `-f`. Use `-f` only when you
understand that the patch was written for a different version of the file: for example a patch that calls functions
added elsewhere in the same development branch may fit the file and still not work on your box.

## What it does, in order

1. Get the patch; refuse it unless it is a plain edit of exactly **one** file (no new, deleted, renamed or binary files,
   no multi-file patch) and carries the hash line.
2. Hash the file and compare (table above). **Nothing is touched until this passes.**
3. Show the plan and ask you to type `yes` (or use `-y`).
4. Back up the file next to it: `<file>.back.<YYYYmmdd-HHMMSS>.core<NNN>`, for example
   `/var/ipfire/connscheduler/lib.pl.back.20261202-153000.core206`.
5. Apply the patch to a **copy** of the file, with no fuzz, and compare the copy with the expected after-hash.
6. Replace the file with the verified copy in one move, and check the hash once more.
7. If any step after the backup fails, the file is put back from the backup. A failure before the replacement leaves the
   file untouched and removes the unused backup.

To undo by hand: `cp -p <the backup> <the file>`.

## Limits

- One file per patch. A patch that touches several files is refused.
- It does not restart anything. If the patched file is read by a running service, restart that service yourself.
- A later core update overwrites the file with the official version. That is what you want once the fix ships.
- A patch for a file that you already changed by hand is refused (exit 3) rather than guessed at.
- `patch` must be GNU patch (IPFire ships it). The tool uses `-F 0` (no fuzz) and `-r /dev/null`.

## Test

```bash
./test_apply_ipfire_patch.sh        # 66 assert checks, no network, no root, temporary files only
```

The reference hashes in the test come from `git hash-object`, independent of the tool's own code.
