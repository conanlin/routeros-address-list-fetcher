# MikroTik External Address List Sync

A MikroTik RouterOS script that automatically fetches IP lists from external web servers and syncs them to firewall address lists.

## Overview

This solution allows you to:
- Maintain IP/CIDR lists on a central web server
- Automatically sync those lists to MikroTik firewall address lists
- Add new entries, remove stale entries, and preserve existing valid entries
- Schedule automatic updates

## Components

| File | Description |
|------|-------------|
| `fetch_address_list.rsc` | Standalone RouterOS script |
| `import_script.rsc` | Import wrapper that creates the script on RouterBoard |
| `external_address_list.txt` | Sample URL configuration file |
| `ip_list.txt` | Sample IP list file |

## IP List Format

Each IP list file should contain one IP or CIDR per line:

```
192.0.2.1/32
192.0.2.10/32
198.51.100.0/24
# Comments are supported
```

**Note:** Subnets must use the correct network address. Invalid entries will not be added.
- `198.51.100.0/24` - Correct
- `198.51.100.1/24` - Incorrect (host bit set)

The filename (without `.txt`) becomes the address list name. For example, `ABC_ACL.txt` creates an address list named `ABC_ACL`.

## Installation

### Step 1: Set Up the Web Server

Host your IP list files on any HTTP server accessible from your MikroTik router.

### Step 2: Create the URL Configuration File

1. Connect to your MikroTik router via WinBox or SSH

2. Create the configuration file on the router's flash storage:
   ```
   /file print file=external_address_list.txt
   ```

3. Edit the file to contain your URLs (one per line):
   ```
   http://192.0.2.100/ABC_ACL.txt
   http://192.0.2.100/BLOCK_LIST.txt
   # Comments are supported
   ```

   Or via terminal:
   ```
   /file set external_address_list.txt contents="http://192.0.2.100/ABC_ACL.txt\r\nhttp://192.0.2.100/BLOCK_LIST.txt"
   ```

### Step 3: Import the Script

#### Method A: Upload and Import

1. Upload `import_script.rsc` to your MikroTik router via WinBox (drag & drop to Files)

2. Import the script:
   ```
   /import import_script.rsc
   ```

#### Method B: Copy & Paste

1. Open the terminal in WinBox
2. Copy the contents of `import_script.rsc` and paste into the terminal

### Step 4: Run the Script

Execute the script manually:
```
/system script run fetch-address-list
```

Check the logs for results:
```
/log print where topics~"script"
```

### Step 5: Verify the Address Lists

```
/ip firewall address-list print where list=ABC_ACL
```

You should see entries with comments like:
```
Auto-added: 2026-02-10 14:30:00 / http://192.0.2.100/ABC_ACL.txt
```

## Scheduling Automatic Updates

To run the script automatically every hour:

```
/system scheduler add name="update-address-list" interval=1h on-event="/system script run fetch-address-list" start-time=startup
```

To modify the interval:
```
/system scheduler set update-address-list interval=30m
```

To disable:
```
/system scheduler disable update-address-list
```

## Using Address Lists in Firewall Rules

Example: Block traffic from a blocklist:
```
/ip firewall filter add chain=forward src-address-list=BLOCK_LIST action=drop comment="Block external blocklist"
```

Example: Allow traffic from an allowlist:
```
/ip firewall filter add chain=forward src-address-list=ABC_ACL action=accept comment="Allow ABC ACL"
```

## Troubleshooting

### Script not found
```
/system script print
```
If `fetch-address-list` is not listed, re-run the import.

### Config file not found
Ensure `external_address_list.txt` exists on the router:
```
/file print where name~"external_address_list"
```

### Fetch failed
- Verify the URL is accessible from the router
- Check DNS resolution or IP connectivity to your web server
- Ensure HTTP (not HTTPS) if the router doesn't have SSL certificates

## Script Behavior

- **Add**: New IPs from the external list are added to the address list
- **Keep**: Existing IPs that match the external list are preserved
- **Remove**: IPs no longer in the external list are removed
- **Comment**: Each entry is tagged with timestamp and source URL

## Requirements

- MikroTik RouterOS 7.x
- HTTP access to the external IP list server
- Script permissions: `read`, `write`, `policy`, `test`

## License

Apache License 2.0
