# ovpnmain.cgi (Core Update 200): a new net-to-net connection cannot be edited ("invalid key") and does not start

Tested on IPFire 2.29 (x86_64), Core Update 200, 2026-11-28.

A new OpenVPN net-to-net connection is stored in `/var/ipfire/ovpn/ovpnconfig` with an **empty state** in the
second field. The Edit page then answers "invalid key", and the connection is not started. Enabling and then
disabling the connection in the web interface repairs it. This folder holds the two-line fix.

## Files in this folder

| File | What it is |
|---|---|
| `ovpnmain.cgi_cu200_bug` | the unmodified `/srv/web/ipfire/cgi-bin/ovpnmain.cgi` of Core Update 200 (5690 lines) |
| `ovpnmain.cgi_cu200_bug_fix` | the same file with the two changed lines (5690 lines) |
| `ovpnmain_cu200_n2n_state.patch` | the unified diff between the two, ready for `patch -p3` on the box |
| `ovpnmain_readme.md` | this file |

## What goes wrong

Line numbers refer to `ovpnmain.cgi_cu200_bug`.

1. **Line 4398** stores the state exactly as the form posted it:
   `$confighash{$key}[0] = $cgiparams{'ENABLED'};`
   If the Enabled value is not posted, nothing supplies a default, and the connection is written with an empty
   state.
2. **Line 3678**, the Edit handler, tests the state for truth:
   `if (! $confighash{$cgiparams{'KEY'}}[0]) { $errormessage = $Lang::tr{'invalid key'}; ... }`
   In Perl an empty string is false, so a connection that exists is reported as "invalid key".
3. **Lines 3285 to 3291**, the Enable/Disable toggle, switch to `off` for anything that is not `off`, and to `on`
   the next time. That is why enabling and disabling brings the state to a real value, and then Edit works.

## The two lines that change

```diff
-		if (! $confighash{$cgiparams{'KEY'}}[0]) {
+		if (! defined $confighash{$cgiparams{'KEY'}}) {
```

```diff
-	$confighash{$key}[0] 		= $cgiparams{'ENABLED'};
+	$confighash{$key}[0] 		= $cgiparams{'ENABLED'} || 'off';
```

Either line alone is enough to let the Edit page open. A new connection now starts as `off`, a real value.

## The two trailing commas

The affected line in `ovpnconfig` also has two extra commas at the end. They are a separate, harmless symptom,
and the patch does **not** change them:

- A new connection and every Edit and Save write the line with **46 fields** (the last two empty):
  `...,HOTP/T30/6,,`. The code sets the OTP state (element 43) and then element 44 to an empty string
  (`ovpnmain.cgi_cu200_bug`, lines 4452 to 4460).
- Enable and Disable reads the line and writes it back with **44 fields**, which is the normal length.

Count the fields of every connection (the first number is the field count, the second the state, the third the
name):

```bash
awk -F, '{print NF, $2, $3}' /var/ipfire/ovpn/ovpnconfig
```

| Step | Result of the command |
|---|---|
| new connection, original file | `46` and an empty state |
| new connection, patched file | `46 off` |
| after Edit and Save | `46 off` |
| after Enable (or Enable and Disable) | `44 on` or `44 off` |

The exported client package does not depend on those two fields. Two packages, one exported from the 46-field
line and one from the 44-field line, are byte-for-byte identical, and both import without a problem on the other
side.

## Apply on the box

Copy `ovpnmain_cu200_n2n_state.patch` to the box, then, as root:

```bash
cp -p /srv/web/ipfire/cgi-bin/ovpnmain.cgi /root/ovpnmain.cgi.orig
patch -p3 -d /srv/web/ipfire/cgi-bin --dry-run < /root/ovpnmain_cu200_n2n_state.patch
patch -p3 -d /srv/web/ipfire/cgi-bin < /root/ovpnmain_cu200_n2n_state.patch
perl -c /srv/web/ipfire/cgi-bin/ovpnmain.cgi
```

The dry run must report the file without errors. `perl -c` must print `syntax OK`.

Roll back:

```bash
cat /root/ovpnmain.cgi.orig > /srv/web/ipfire/cgi-bin/ovpnmain.cgi
```

Keep the backup outside `/srv/web/ipfire/cgi-bin`: a copy in that folder is an executable script next to the
live one.

## Test

1. In the web interface add a net-to-net connection with a name of your choice, and leave Enabled unticked.
2. Run the `awk` command above. It must print `46 off`. With the original file the state is empty.
3. Click Edit on the new row. The page must open. With the original file the answer is "invalid key".
4. Remove the test connection.

## Not changed by this patch

- The two trailing commas (see above).
- The Edit and Save writes the digest field (`DAUTH`, element 39) as empty when it was set before. With an AES-GCM
  cipher the digest is not used, so nothing breaks. With a CBC cipher the exported config would carry `auth `
  without a value.
- The client package export (lines 2285 to 2414) writes `remote` from the Roadwarrior's `VPN_IP`, a `status` path
  with an empty connection name (`$cgiparams{'NAME'}` is not posted by the download action), and a carriage
  return after the `pkcs12` line (`\r\n`, lines 1376 and 2376). The import on the other side copies these lines as
  they are and appends a correct `status` line. The import accepts the package anyway.
