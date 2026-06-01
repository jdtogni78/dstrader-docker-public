#!/bin/bash

. ~/dstrader_config.sh
. $DSTRADER_DIR/opt/log.sh

function is_running() {
  pid=$1
  ps -p $pid > /dev/null
}

function kill_pid() {
  pid=$1
  what=$2
  if is_running $pid; then
    logInfo "[kill_pid] $what ($pid) is still running, terminating"
    kill $pid
    rm ~/.${what}_pid 2> /dev/null
  fi
}

function wait_pid() {
  what=$1
  pid=$2
  retry=$3
  while is_running $pid && [ $retry -gt 0 ]; do
    logInfo "[wait_pid] waiting $what ($pid) $retry..."
    # 10 seconds
    sleep 10
    retry=$((retry-1))
  done
  if is_running $pid; then
    logInfo "[wait_pid] $what ($pid) has not finished"
  fi
}
