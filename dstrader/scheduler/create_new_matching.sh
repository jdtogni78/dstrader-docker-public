#!/usr/bin/env bash

export FF_PORT=$1
export MR=$2

. familyfund_bashlib.sh

echo "Using Matching Rule: $MR"

ff_get matching_rules/$MR

# run funds report
# NOTE: queue must be running
echo -e "\nAdd matching to accounts"
for acct in {7..12} ; do
    echo Account $acct
    DATA="{\"account_id\": $acct, \"matching_rule_id\": $MR}"
    ff_post account_matching_rules "${DATA}"
done

