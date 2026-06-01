#!/bin/bash
cd "$(dirname "$0")"
. ~/dstrader_config.sh

${DSTRADER_DIR}/init.d/vnc stop
${DSTRADER_DIR}/init.d/xorg stop
