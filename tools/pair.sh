#!/bin/sh
# One-time setup: let this computer's SSH key log in to the iPad as root, which installing apps needs.
# Asks for the iPad's `mobile` password (once to log in, once for sudo).
set -e
here=$(cd "$(dirname "$0")" && pwd)
key=$(cat "${1:-$HOME/.ssh/id_ed25519.pub}")
SSH_FLAGS=-t "$here/ipad.sh" mobile "sudo sh -c 'mkdir -p ~root/.ssh && chmod 700 ~root/.ssh && touch ~root/.ssh/authorized_keys && (grep -qF \"$key\" ~root/.ssh/authorized_keys || echo \"$key\" >> ~root/.ssh/authorized_keys) && chmod 600 ~root/.ssh/authorized_keys'"
"$here/ipad.sh" root 'echo "Paired. Logged in as $(id -un)."'
