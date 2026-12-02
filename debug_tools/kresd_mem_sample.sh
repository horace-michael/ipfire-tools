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
# VERSION: 1.0 2026-11-30
# CLASS: HELPER (hourly cron job, also fine by hand)
#
# kresd_mem_sample.sh: one log line per Knot Resolver worker (kresd) with its memory.
#
# Why: a resolver that keeps growing until the machine runs out of memory (Unbound on Core Update 200 does)
# has to be caught by a long measurement. The WebUI memory graph shows the whole system, not one process.
# Rss includes the cache file that kresd maps (it fills up to its size limit without any leak); Anonymous is
# the heap, and a heap that rises over days is the sign of a leak. Both in kB.
#
# Install on IPFire (Core Update 206, as root; run-parts in fcron runs it once an hour at minute 01):
#   cp kresd_mem_sample.sh /etc/fcron.hourly/kresd-mem-sample ; chmod 755 /etc/fcron.hourly/kresd-mem-sample
# The installed name has no dot on purpose (run-parts skips names with a dot). Read the log with
#   tail /var/log/kresd_mem.log     (line: date time pid=N rss_kb=N anon_kb=N)
# New pids in the log mean the resolver restarted (a Save on the DNS page does that). A restart and
# "kresctl cache clear" reset the measurement.

set -u

VERSION="1.0 2026-11-30"
LOG="/var/log/kresd_mem.log"
DEBUG=false
DRY_RUN=false

usage() {
    cat << EOT
kresd_mem_sample.sh ${VERSION}: log the memory of every Knot Resolver worker

Usage: kresd_mem_sample.sh [options]

  -o, --log FILE   log file to append to (default: ${LOG})
  -d, --debug      show what is read
  -D, --dry-run    print the lines, do not write the log
  -v, --version    show the version
  -h, --help       show this help

Line format: YYYY-MM-DD HH:MM pid=N rss_kb=N anon_kb=N  (rss_kb includes the mapped cache; anon_kb is the heap)
EOT
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|--log) [[ -n "${2:-}" ]] || { echo "kresd_mem_sample: $1 needs a value" >&2; exit 2; }; LOG="$2"; shift ;;
        -d|--debug) DEBUG=true ;;
        -D|--dry-run) DRY_RUN=true ;;
        -v|--version) echo "kresd_mem_sample.sh ${VERSION}"; exit 0 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "kresd_mem_sample: unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done

emit() {
    if [[ "${DRY_RUN}" == true ]]; then printf '%s\n' "$1"; else printf '%s\n' "$1" >> "${LOG}"; fi
}

found=0
while read -r pid; do
    [[ -r "/proc/${pid}/smaps_rollup" ]] || continue
    r=""; a=""
    while read -r k v _; do
        case "${k}" in
            Rss:) r="${v}" ;;
            Anonymous:) a="${v}" ;;
        esac
    done < "/proc/${pid}/smaps_rollup"
    printf -v d '%(%F %H:%M)T' -1
    printf -v line '%s pid=%s rss_kb=%s anon_kb=%s' "${d}" "${pid}" "${r}" "${a}"
    if [[ "${DEBUG}" == true ]]; then echo "kresd_mem_sample: pid ${pid}: ${line}" >&2; fi
    emit "${line}"
    found=1
done < <(pgrep -x kresd)

if [[ "${found}" -eq 0 ]]; then
    printf -v d '%(%F %H:%M)T' -1
    emit "${d} no kresd process running"
fi
