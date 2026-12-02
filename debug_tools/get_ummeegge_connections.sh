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


# Commit hash
COMMIT="854f27f086b57d688224beabc24fffbdd5b4f76f"

# Read current core version
CORE=$(cat /opt/pakfire/db/core/mine)

# Create target directories if they don't exist
mkdir -p /srv/web/ipfire/cgi-bin
mkdir -p /var/ipfire/langs

# 0. Fetch README from commit and save as readme_<commit>.txt
wget -O commit_${COMMIT}.patch \
"https://git.ipfire.org/?p=people/ummeegge/ipfire-2.x.git;a=patch;h=${COMMIT}"
# Extract only the commit message (everything before the first diff marker)
sed -n '/^---$/q;p' commit_${COMMIT}.patch > readme_${COMMIT}.txt


# --- Backup existing files before overwriting ---
backup_file() {
    local filepath="$1"
    local backup="${filepath}_core${CORE}"

    if [ -f "$filepath" ]; then
        if [ -f "$backup" ]; then
            # If backup already exists, don't overwrite it
            echo "Backup already exists for $filepath → $backup (skipping)"
        else
            cp -p "$filepath" "$backup"
            echo "Backed up $filepath → $backup"
        fi
    fi
}

# Backup CGI files
backup_file /srv/web/ipfire/cgi-bin/connections.cgi
backup_file /srv/web/ipfire/cgi-bin/get_table.cgi

# Backup language files
backup_file /var/ipfire/langs/de.pl
backup_file /var/ipfire/langs/en.pl

# --- Download new files ---
# 1. connections.cgi → /srv/web/ipfire/cgi-bin
wget -O /srv/web/ipfire/cgi-bin/connections.cgi \
"https://git.ipfire.org/?p=people/ummeegge/ipfire-2.x.git;a=blob_plain;f=html/cgi-bin/connections.cgi;hb=${COMMIT}"
chmod 755 /srv/web/ipfire/cgi-bin/connections.cgi

# 2. get_table.cgi → /srv/web/ipfire/cgi-bin
wget -O /srv/web/ipfire/cgi-bin/get_table.cgi \
"https://git.ipfire.org/?p=people/ummeegge/ipfire-2.x.git;a=blob_plain;f=html/cgi-bin/get_table.cgi;hb=${COMMIT}"
chmod 755 /srv/web/ipfire/cgi-bin/get_table.cgi

# 3. de.pl → /var/ipfire/langs
wget -O /var/ipfire/langs/de.pl \
"https://git.ipfire.org/?p=people/ummeegge/ipfire-2.x.git;a=blob_plain;f=langs/de/cgi-bin/de.pl;hb=${COMMIT}"

# 4. en.pl → /var/ipfire/langs
wget -O /var/ipfire/langs/en.pl \
"https://git.ipfire.org/?p=people/ummeegge/ipfire-2.x.git;a=blob_plain;f=langs/en/cgi-bin/en.pl;hb=${COMMIT}"

echo "README and all 4 files downloaded successfully."
echo "CGI files set to chmod 755 (executable)."

