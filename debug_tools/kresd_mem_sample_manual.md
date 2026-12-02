# kresd_mem_sample.sh: how to install and read it

Script: `debug_tools/kresd_mem_sample.sh` in this repository (version 1.0)
Tested on IPFire 2.29, Core Update 206 (Knot Resolver, two `kresd` workers).

## What it is for

Unbound on Core Update 200 keeps growing until the machine runs out of memory, and only a restart gives the memory
back. Knot Resolver is the resolver of Core Update 206. This tool answers one question over days and weeks: does the
memory of `kresd` grow? The memory graph in the web interface (`memory.cgi`) draws the whole system and has no
per-process data, so it cannot answer that.

Once an hour the script writes one line per `kresd` worker into a log file. Nothing else: it changes no setting,
opens no network connection and does not touch the resolver.

## Where it lands and how it runs

| What | Path on the IPFire box | Notes |
|---|---|---|
| The script | `/etc/fcron.hourly/kresd-mem-sample` | executable, owner root, **no dot in the name** (the cron runner skips names with a dot) |
| The schedule | IPFire's own fcron job `run-parts /etc/fcron.hourly` | runs at minute 01 of every hour; nothing to configure |
| The log | `/var/log/kresd_mem.log` | one line per worker per hour, appended; created on the first run |

### Install (as root, on the IPFire box)

Copy the script to the box (for example into `/root`), then:

```bash
cp /root/kresd_mem_sample.sh /etc/fcron.hourly/kresd-mem-sample
chmod 755 /etc/fcron.hourly/kresd-mem-sample
/etc/fcron.hourly/kresd-mem-sample -d
tail -n 2 /var/log/kresd_mem.log
```

The `-d` run writes the first line at once and prints it on the screen, so you see that it works without waiting for
the next full hour. After that the hourly job does the rest.

### Remove

```bash
rm /etc/fcron.hourly/kresd-mem-sample
```

The log file stays; delete `/var/log/kresd_mem.log` by hand if you do not want it.

## What the log contains

One line per `kresd` process and per run:

```
2026-11-30 11:30 pid=13591 rss_kb=34584 anon_kb=9636
2026-11-30 11:30 pid=13592 rss_kb=34664 anon_kb=8860
```

| Field | Meaning |
|---|---|
| date and time | when the line was written (the box's local time) |
| `pid=` | the process id of one worker. A new pid means the resolver was restarted |
| `rss_kb=` | resident memory of the worker in kB. It **includes the cache file** that `kresd` maps into memory (`/var/cache/knot-resolver`, limit 256 MB), so it rises as the cache fills, without any leak. On its own it proves nothing |
| `anon_kb=` | anonymous memory (the heap) in kB. **This is the number to watch.** A heap that rises steadily over days is the sign of a leak |

If no `kresd` is running at the time, the line reads `2026-11-30 11:30 no kresd process running`. That is a gap in
the service, and worth looking at.

Size: two workers and 24 runs a day make 48 lines, about 3.5 kB a day, about 1.3 MB a year. Nothing in this tool
rotates the file, and IPFire's own log rotation was not checked for it, so it simply keeps growing slowly.

## How to read it

Last lines:

```bash
tail -n 6 /var/log/kresd_mem.log
```

The change of the heap per worker, from the first to the last line of the log:

```bash
awk '{ p=$3; sub("pid=","",p); a=$5; sub("anon_kb=","",a); if (!(p in f)) { f[p]=a; t0[p]=$1" "$2 } l[p]=a; t1[p]=$1" "$2 } END { for (p in f) printf "pid %s: %s anon=%d kB -> %s anon=%d kB (change %+d kB)\n", p, t0[p], f[p], t1[p], l[p], l[p]-f[p] }' /var/log/kresd_mem.log
```

The pids that appear in the log (more than the number of workers means the resolver restarted in between):

```bash
awk '{ print $3 }' /var/log/kresd_mem.log | sort -u
```

How to judge:

- `anon_kb` roughly flat, or going up and down in a small band: no leak.
- `anon_kb` of the same pid rising day after day without falling back: a leak. Compare the first and the last day.
- `rss_kb` rising while `anon_kb` stays flat: the cache is filling. Normal until it reaches its limit.
- A restart (new pids) or `kresctl cache clear` resets the measurement. Do not do either during a long test. A Save on
  the DNS page restarts the resolver.

The web interface graph (Status, Memory, month view) shows the whole system next to it; use both.

## Options (also for a manual run)

```bash
/etc/fcron.hourly/kresd-mem-sample -h
```

| Option | Meaning |
|---|---|
| `-o FILE`, `--log FILE` | write to another log file |
| `-d`, `--debug` | also print each line on the screen |
| `-D`, `--dry-run` | print the lines and write nothing |
| `-v`, `--version` | show the version |
| `-h`, `--help` | show the help |

An unknown option prints a message and exits with code 2.

## What was checked

On a Core Update 206 test machine: both workers logged, `-v`, `-D` (nothing written), `-d` and an unknown option
(exit 2) behave as described. A first baseline: after 18 hours of running, the heap was about 9.6 and 8.9 MB per
worker, and the resident memory about 34.6 MB each. Whether the heap grows over weeks was not yet known when this
was written.
