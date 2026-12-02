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


CPU_BASE_DIR="/sys/devices/system/cpu"
CPUINFO_FILE="/proc/cpuinfo"

echo "===== CPU Model Information ====="
# Extract unique model name(s) from /proc/cpuinfo
grep -m 1 "model name" "$CPUINFO_FILE" | awk -F: '{print $2}' | sed 's/^ *//'
echo "----------------------------------"
echo ""

# Iterate through all CPU directories
for cpu_dir in "$CPU_BASE_DIR"/cpu[0-9]*; do
    CPU_NUM=$(basename "$cpu_dir")
    CPUFREQ_DIR="$cpu_dir/cpufreq"

    echo "===== $CPU_NUM Configuration ====="

    # Show CPU vendor and model info for this core
    echo "Vendor ID: $(grep "vendor_id" "$CPUINFO_FILE" | sed -n "$(( ${CPU_NUM#cpu} + 1 ))p" | awk -F: '{print $2}' | sed 's/^ *//')"
    echo "Model Name: $(grep "model name" "$CPUINFO_FILE" | sed -n "$(( ${CPU_NUM#cpu} + 1 ))p" | awk -F: '{print $2}' | sed 's/^ *//')"
    echo "CPU MHz: $(grep "cpu MHz" "$CPUINFO_FILE" | sed -n "$(( ${CPU_NUM#cpu} + 1 ))p" | awk -F: '{print $2}' | sed 's/^ *//')"
    echo ""

    # Check if cpufreq directory exists
    if [ -d "$CPUFREQ_DIR" ]; then
        for file in "$CPUFREQ_DIR"/*; do
            if [ -f "$file" ]; then
                echo "File: $(basename "$file")"
                cat "$file"
                echo "----------------------------------"
            fi
        done
    else
        echo "cpufreq directory not found for $CPU_NUM"
    fi
    echo ""
done

exit

#!/bin/bash

CPU_BASE_DIR="/sys/devices/system/cpu"

# Find all CPU directories (e.g., cpu0, cpu1, ...)
for cpu_dir in "$CPU_BASE_DIR"/cpu[0-9]*; do
    CPU_NUM=$(basename "$cpu_dir")
    CPUFREQ_DIR="$cpu_dir/cpufreq"

    # Check if cpufreq directory exists for this CPU
    if [ -d "$CPUFREQ_DIR" ]; then
        echo "===== $CPU_NUM Configuration ====="

        # Iterate over each file in cpufreq directory
        for file in "$CPUFREQ_DIR"/*; do
            if [ -f "$file" ]; then
                echo "File: $(basename "$file")"
                cat "$file"
                echo "----------------------------------"
            fi
        done
        echo ""
    else
        echo "===== $CPU_NUM has no cpufreq directory ====="
        echo ""
    fi
done
