# ipfire-tools

Collection of automation tools for IPFire administration. MIT licence.

## Tools

| Tool | What it does |
|---|---|
| [`system_fixes/apply_ipfire_patch/`](system_fixes/apply_ipfire_patch/README.md) | Apply **one official IPFire patch to one file**, safely: it proves the file is the right one, makes a backup, applies the patch to a copy, checks the result, and puts the file back if anything fails. |

### apply_ipfire_patch.sh: apply an official fix before the next core update

The IPFire team often fixes a bug in git weeks before the fix reaches an update. The bug report links to the commit.
This tool takes that link and applies the fix for you, so you do not need to know how `patch` works.

Example: bug [14810](https://bugzilla.ipfire.org/show_bug.cgi?id=14810) (Scheduled Actions fail when started from cron),
on Core Update 206. Run as `root` on the IPFire box:

```bash
# 1. get the script
curl -L -O https://raw.githubusercontent.com/horace-michael/ipfire-tools/master/system_fixes/apply_ipfire_patch/apply_ipfire_patch.sh
chmod +x apply_ipfire_patch.sh

# 2. test first: changes nothing
./apply_ipfire_patch.sh -f -D -p 'https://git.ipfire.org/?p=ipfire-2.x.git;a=commit;h=f8753683af0116c6f9c2705bbefe6a6448d3fa31' -t /var/ipfire/connscheduler/lib.pl

# 3. apply it (asks you to type yes)
./apply_ipfire_patch.sh -f -p 'https://git.ipfire.org/?p=ipfire-2.x.git;a=commit;h=f8753683af0116c6f9c2705bbefe6a6448d3fa31' -t /var/ipfire/connscheduler/lib.pl
```

The full guide (how the check works, what `-f` means, the backup name, how to undo) is in
[`system_fixes/apply_ipfire_patch/README.md`](system_fixes/apply_ipfire_patch/README.md).

## Use at your own risk

These are helpers for administrators. Read what a tool does before you run it as `root`, and make a backup of your
IPFire first (`apply_ipfire_patch.sh` also makes its own backup of the file it changes).

## Changes

See [CHANGELOG.md](CHANGELOG.md).
