#!/bin/sh
# Run a command on the USB-attached iPad: tools/ipad.sh [user] command...
here=$(cd "$(dirname "$0")" && pwd)
user=$1; shift
exec ssh $SSH_FLAGS -o HostKeyAlias=sketch-ipad -o StrictHostKeyChecking=accept-new \
    -o ProxyCommand="python3 '$here/usbssh.py' 22" "$user@ipad" "$@"
