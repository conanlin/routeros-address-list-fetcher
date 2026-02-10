# MikroTik Import Script
# This script creates the fetch-address-list script and optionally schedules it
#
# Usage:
#   1. Upload this file to your MikroTik router
#   2. Run: /import import_script.rsc
#
# Or paste the contents directly into the terminal

# Remove existing script if present
:do { /system script remove [find name="fetch-address-list"] } on-error={}

# Create the script
/system script add name="fetch-address-list" policy=read,write,policy,test source={
# MikroTik RouterOS Script: Fetch and Sync External Address Lists
# This script reads a URL list file from flash and processes each IP list
#
# Configuration:
#   Create a file "external_address_list.txt" on flash with URLs (one per line):
#   http://192.0.2.100/ABC_ACL.txt
#   http://192.0.2.100/BLOCK_LIST.txt
#   # Comments are supported
#
# Expected IP list format (one IP/CIDR per line, filename = address list name):
#   192.0.2.1/32
#   198.51.100.0/24
#
# Usage: Run manually or schedule with /system scheduler

# Configuration file on flash storage (contains URLs, one per line)
:local configFile "external_address_list.txt"

# Read URLs from config file
:local urlListContent ""
:do {
    :set urlListContent [/file get $configFile contents]
} on-error={
    :log error "Config file '$configFile' not found. Please create it with URLs."
    :error "Config file not found"
}

:if ([:len $urlListContent] = 0) do={
    :log error "Config file '$configFile' is empty. Please add URLs."
    :error "Config file is empty"
}

# Function to process a single IP list URL
:global processIpList do={
    :local url $1

    :log info "Processing URL: $url"

    # Extract filename from URL to use as list name
    # Find last "/" in URL
    :local listName ""
    :local lastSlash 0
    :for i from=0 to=([:len $url] - 1) do={
        :if ([:pick $url $i ($i + 1)] = "/") do={
            :set lastSlash ($i + 1)
        }
    }
    :set listName [:pick $url $lastSlash [:len $url]]

    # Remove .txt extension if present
    :local extPos [:find $listName ".txt"]
    :if ($extPos != nil) do={
        :set listName [:pick $listName 0 $extPos]
    }

    :log info "Address list name: $listName"

    # Generate unique filename from URL
    :local fileName "iplist_temp.txt"

    # Fetch the file
    :do {
        /tool fetch url=$url dst-path=$fileName mode=http
    } on-error={
        :log error "Failed to fetch IP list from $url"
        :return false
    }

    # Wait for file to be fully written
    :delay 1s

    # Read the file content
    :local fileContent ""
    :do {
        :set fileContent [/file get $fileName contents]
    } on-error={
        :log error "Failed to read downloaded file for $url"
        :return false
    }

    # Variables
    :local ipList [:toarray ""]

    # Parse file line by line
    :local lineStart 0
    :local contentLen [:len $fileContent]

    :for i from=0 to=$contentLen do={
        :local char ""
        :if ($i < $contentLen) do={
            :set char [:pick $fileContent $i ($i + 1)]
        }

        :if ($char = "\n" || $char = "\r" || $i = $contentLen) do={
            :if ($i > $lineStart) do={
                :local line [:pick $fileContent $lineStart $i]
                # Remove trailing \r if present
                :if ([:len $line] > 0) do={
                    :if ([:pick $line ([:len $line] - 1) [:len $line]] = "\r") do={
                        :set line [:pick $line 0 ([:len $line] - 1)]
                    }
                }
                # Trim leading spaces
                :while ([:len $line] > 0 && [:pick $line 0 1] = " ") do={
                    :set line [:pick $line 1 [:len $line]]
                }
                # Trim trailing spaces
                :while ([:len $line] > 0 && [:pick $line ([:len $line] - 1) [:len $line]] = " ") do={
                    :set line [:pick $line 0 ([:len $line] - 1)]
                }
                # Skip empty lines and comments
                :if ([:len $line] > 0 && [:pick $line 0 1] != "#") do={
                    :set ipList ($ipList, $line)
                }
            }
            :set lineStart ($i + 1)
        }
    }

    :log info "Processing address list: $listName with $[:len $ipList] entries"

    # Get existing entries in the address list
    :local existingIPs [:toarray ""]
    :foreach entry in=[/ip firewall address-list find list=$listName] do={
        :local addr [/ip firewall address-list get $entry address]
        :set existingIPs ($existingIPs, $addr)
    }

    :log info "Found $[:len $existingIPs] existing entries in $listName"

    # Add new IPs that don't exist
    :foreach ip in=$ipList do={
        :local found false
        # Normalize IP for comparison: MikroTik stores x.x.x.x/32 as just x.x.x.x
        :local ipNormalized $ip
        :if ([:find $ip "/32"] = ([:len $ip] - 3)) do={
            :set ipNormalized [:pick $ip 0 ([:len $ip] - 3)]
        }
        :foreach existing in=$existingIPs do={
            :if ($ip = $existing || $ipNormalized = $existing) do={
                :set found true
            }
        }

        :if ($found = false) do={
            :do {
                :local timestamp ([/system clock get date] . " " . [/system clock get time])
                /ip firewall address-list add list=$listName address=$ip comment="Auto-added: $timestamp / $url"
                :log info "Added $ip to $listName"
            } on-error={
                :log warning "Failed to add $ip to $listName (may be invalid)"
            }
        }
    }

    # Remove IPs that are no longer in the list
    :foreach entry in=[/ip firewall address-list find list=$listName] do={
        :local addr [/ip firewall address-list get $entry address]
        :local found false

        :foreach ip in=$ipList do={
            # Normalize IP for comparison: MikroTik stores x.x.x.x/32 as just x.x.x.x
            :local ipNormalized $ip
            :if ([:find $ip "/32"] = ([:len $ip] - 3)) do={
                :set ipNormalized [:pick $ip 0 ([:len $ip] - 3)]
            }
            :if ($ip = $addr || $ipNormalized = $addr) do={
                :set found true
            }
        }

        :if ($found = false) do={
            /ip firewall address-list remove $entry
            :log info "Removed $addr from $listName"
        }
    }

    # Cleanup
    /file remove $fileName

    :log info "Address list $listName sync completed successfully"
    :return true
}

# Parse URLs line by line from config file
:local urls [:toarray ""]
:local lineStart 0
:local contentLen [:len $urlListContent]

:for i from=0 to=$contentLen do={
    :local char ""
    :if ($i < $contentLen) do={
        :set char [:pick $urlListContent $i ($i + 1)]
    }

    :if ($char = "\n" || $char = "\r" || $i = $contentLen) do={
        :if ($i > $lineStart) do={
            :local line [:pick $urlListContent $lineStart $i]
            # Remove trailing \r if present
            :if ([:len $line] > 0) do={
                :if ([:pick $line ([:len $line] - 1) [:len $line]] = "\r") do={
                    :set line [:pick $line 0 ([:len $line] - 1)]
                }
            }
            # Skip empty lines and comments
            :if ([:len $line] > 0 && [:pick $line 0 1] != "#") do={
                :set urls ($urls, $line)
            }
        }
        :set lineStart ($i + 1)
    }
}

:log info "Found $[:len $urls] URLs to process"

# Process each URL
:foreach url in=$urls do={
    $processIpList $url
}

# Cleanup global functions
:set processIpList

:log info "All address lists have been processed"
}

:log info "Script 'fetch-address-list' has been created successfully"

# Optional: Create a scheduler to run the script periodically
# Uncomment the lines below to enable automatic updates every hour

# :do { /system scheduler remove [find name="update-address-list"] } on-error={}
# /system scheduler add name="update-address-list" interval=1h on-event="/system script run fetch-address-list" start-time=startup
# :log info "Scheduler 'update-address-list' has been created (runs every hour)"

:log info "Import complete. Run the script with: /system script run fetch-address-list"
