#!/bin/bash
# Double-click me in Finder to build, install and start Desktop Dog.
cd "$(dirname "$0")"
bash ./build.sh
status=$?
echo ""
if [ $status -eq 0 ]; then echo "All done! You can close this window."; else echo "Something went wrong (see above)."; fi
