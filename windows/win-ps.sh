#!/usr/bin/env bash
# Run a PowerShell script on a Windows machine over OpenSSH, without quoting hell.
#
#   win-ps.sh <ssh-host> <script.ps1>     run a file
#   ... | win-ps.sh <ssh-host>            run stdin
#
# The script is UTF-16LE base64 encoded and passed with -EncodedCommand, so
# quotes, $ signs, pipes and Chinese text survive the trip. A small preamble
# silences the progress bar, keeps errors non-fatal and forces UTF-8 output.
#
# Prerequisite: OpenSSH Server on the Windows host and key login working
# (`ssh host` with no password). If the key user is in Administrators, the
# SSH session already runs elevated.
set -euo pipefail
host="${1:?usage: win-ps.sh <ssh-host> [script.ps1]}"
if [ $# -ge 2 ]; then src=$(cat "$2"); else src=$(cat); fi
pre='$ProgressPreference="SilentlyContinue";$ErrorActionPreference="Continue";[Console]::OutputEncoding=[Text.Encoding]::UTF8;$OutputEncoding=[Text.Encoding]::UTF8;'
enc() { printf '%s' "$1" | iconv -f UTF-8 -t UTF-16LE | base64 -w0; }
ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30 "$host" \
  "powershell -NoProfile -NonInteractive -OutputFormat Text -EncodedCommand $(enc "$pre")$(enc "$src")" \
  2>/dev/null | tr -d '\r' | grep -v '^#< CLIXML' | grep -v '^<Objs '
