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

###############################################################################
# dns_mode_check.sh
# Diagnose unbound operating mode (forwarder vs recursor) and DNS health.
# Mirrors the logic used by IPFire's dns.cgi status page.
# Run as root on IPFire.
# Version 1.1 2026-09-17
###############################################################################

VERSION="1.1 2026-09-17"
SERVERS_FILE="/var/ipfire/dns/servers"
DNS_TEST_HOST="ping.ipfire.org"

usage() {
    printf "Usage: %s [-h|--help] [-v|--version]\n" "$(basename "${0}")"
    printf "\n"
    printf "Diagnose unbound operating mode and DNS health on IPFire.\n"
    printf "Mirrors the detection logic used by IPFire's dns.cgi status page.\n"
    printf "\n"
    printf "Options:\n"
    printf "  -h, --help       Show this help message and exit\n"
    printf "  -v, --version    Show version and exit\n"
    printf "\n"
    printf "Output sections:\n"
    printf "  [1] Unbound mode        FORWARDER or RECURSOR (via unbound-control forward)\n"
    printf "  [2] Configured servers  IP + DoT TLS SNI hostname (from config, not rDNS)\n"
    printf "  [3] Resolution test     dig @127.0.0.1 %s\n" "${DNS_TEST_HOST}"
    printf "  [4] TCP/53 RETURN rule  GeoIP bypass workaround status in OUTGOINGFW\n"
    printf "  [5] SERVFAIL count      Today's error count from /var/log/messages\n"
}

while [[ $# -gt 0 ]]; do
    case "${1}" in
        -h|--help)    usage; exit 0 ;;
        -v|--version) printf "%s version %s\n" "$(basename "${0}")" "${VERSION}"; exit 0 ;;
        *) printf "ERROR: Unknown option '%s'\n" "${1}" >&2; usage >&2; exit 1 ;;
    esac
done

echo "============================================================"
echo "  DNS MODE CHECK — $(hostname | cut -d. -f1) — $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================================"

# --- 1. Unbound operating mode ---
echo ""
echo "[1] UNBOUND MODE"
fwd=$(unbound-control forward 2>/dev/null)
if [[ "${fwd}" =~ ^off ]]; then
    echo "    Mode   : RECURSOR (no upstream forwarders active)"
    echo "    Warning: unbound contacts authoritative servers directly"
    RECURSOR=1
else
    echo "    Mode   : FORWARDER"
    echo "    Targets: ${fwd}"
    RECURSOR=0
fi

# --- 2. Configured DNS servers ---
echo ""
echo "[2] CONFIGURED DNS SERVERS (/var/ipfire/dns/servers)"
printf "    %-10s %-18s %-35s %s\n" "STATUS" "IP" "TLS HOSTNAME (DoT SNI)" "REMARK"
printf "    %-10s %-18s %-35s %s\n" "----------" "------------------" "-----------------------------------" "------"
enabled_count=0
if [[ -f "${SERVERS_FILE}" ]]; then
    while IFS=',' read -r id ip tls_hostname status remark; do
        [[ "${id}" =~ ^# ]] && continue
        [[ -z "${id}" ]] && continue
        tag="disabled"
        [[ "${status}" == "enabled" ]] && { tag="ENABLED"; (( enabled_count++ )); }
        printf "    [%-8s] %-18s %-35s %s\n" "${tag}" "${ip}" "${tls_hostname}" "${remark}"
    done < "${SERVERS_FILE}"
else
    echo "    servers file not found"
fi
echo "    Enabled: ${enabled_count} of $(grep -c '^[0-9]' "${SERVERS_FILE}" 2>/dev/null) configured"

# --- 3. DNS resolution test ---
echo ""
echo "[3] DNS RESOLUTION TEST (dig @127.0.0.1 ${DNS_TEST_HOST})"
result=$(dig @127.0.0.1 "${DNS_TEST_HOST}" +short +timeout=5 +retry=0 2>/dev/null)
if [[ -n "${result}" ]]; then
    echo "    Status : WORKING"
    echo "    Answer : ${result}"
else
    echo "    Status : BROKEN (no answer)"
fi

# --- 4. TCP/53 RETURN rule (GeoIP bypass workaround) ---
echo ""
echo "[4] TCP/53 RETURN RULE IN OUTGOINGFW (firewall-local workaround)"
if iptables --wait -t filter -C OUTGOINGFW -o ppp0 -p tcp --dport 53 -j RETURN 2>/dev/null; then
    echo "    OUTGOINGFW : PRESENT — recursor TCP/53 traffic bypasses GeoIP blocks"
else
    echo "    OUTGOINGFW : MISSING — recursor mode will be blocked by GeoIP exit policy"
fi

# --- 5. Recent SERVFAIL count ---
echo ""
echo "[5] SERVFAIL / TIMEOUT COUNT (today in /var/log/messages)"
today=$(date '+%b %e' | tr -s ' ')
count=$(grep "${today}" /var/log/messages 2>/dev/null | \
        grep -c 'SERVFAIL\|upstream server timeout\|no server to query')
echo "    Today (${today}) : ${count} events"

# --- 6. Summary ---
echo ""
echo "------------------------------------------------------------"
if [[ "${RECURSOR}" -eq 1 ]]; then
    echo "  SUMMARY: RECURSOR MODE"
    if iptables --wait -t filter -C OUTGOINGFW -o ppp0 -p tcp --dport 53 -j RETURN 2>/dev/null; then
        echo "  GeoIP bypass rule is active — DNS traffic flows"
    else
        echo "  WARNING: GeoIP bypass rule MISSING — DNS will be blocked"
    fi
    [[ "${enabled_count}" -eq 0 ]] && \
        echo "  ACTION : Enable at least one upstream DNS server to exit recursor mode"
else
    echo "  SUMMARY: FORWARDER MODE — ${enabled_count} upstream server(s) active"
fi
echo "------------------------------------------------------------"
