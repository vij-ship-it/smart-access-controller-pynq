#!/bin/bash
# Start the dashboard bridge on the PYNQ-Z2.
# Copy this folder (sac_server.py, sac.bit, sac.hwh) to /home/xilinx/sac/ first.
cd "$(dirname "$0")"
if [ -f /etc/profile.d/pynq_venv.sh ]; then source /etc/profile.d/pynq_venv.sh; fi   # PYNQ v3.x
if [ -f /etc/profile.d/xrt_setup.sh ]; then source /etc/profile.d/xrt_setup.sh; fi
exec sudo -E env "PATH=$PATH" python3 sac_server.py "$@"
