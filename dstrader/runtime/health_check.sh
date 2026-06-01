#!/bin/bash

# Specify the path to the "prod" directory
directory="/var/log/dstrader/prod"

# Specify the pattern to grep for
date="$(date +'%Y-%m-%d' -d '2 days ago')"
grep_pattern_proc="Processing account.*source .* @ prod"
grep_pattern_email="Sending email"
grep_pattern_end="Daily run end"
grep_pattern_noupdate="No updates to portfolio: wont send email"

# move away zeroed files
find "$directory" -maxdepth 1 -size 0 -exec mv {} "${directory}/zeroed/" \;

# Find files updated in the last 2 days
recent_files=$(ls ${directory}/*${date}*)

# Create temporary files to store the results of the grep command
temp_file_proc=$(mktemp)
temp_file_email=$(mktemp)
temp_file_end=$(mktemp)
temp_file_noupdate=$(mktemp)

MAIL=mail
MAIL_OPTS="s"
MAIL_TO="redacted2@users.noreply"

echo "Date: $date"
echo "Recent files: $recent_files"
echo "Looking for patterns:"
echo "  - Processing account: ${grep_pattern_proc}"
echo "  - Email: ${grep_pattern_email}"
echo "  - Daily run end: ${grep_pattern_end}"
echo "  - No update: ${grep_pattern_noupdate}"

# Check if there are any recent files
if [ -n "$recent_files" ]; then
    # Loop through each recent file and grep for the pattern
    for file in $recent_files; do
        echo "Searching in: $file"
        zgrep "${date}.*${grep_pattern_proc}" "$file" >> $temp_file_proc
        zgrep "${date}.*${grep_pattern_email}" "$file" >> $temp_file_email
        zgrep "${date}.*${grep_pattern_end}" "$file" >> $temp_file_end
        zgrep "${date}.*${grep_pattern_noupdate}" "$file" >> $temp_file_noupdate
    done

    echo "Results:"
    echo "  Proc matches: $(wc -l < $temp_file_proc)"
    echo "  Email matches: $(wc -l < $temp_file_email)"
    echo "  End matches: $(wc -l < $temp_file_end)"
    echo "  No update matches: $(wc -l < $temp_file_noupdate)"

    proc=$(cat $temp_file_proc $temp_file_email $temp_file_noupdate $temp_file_end)
    echo "PROC: $proc"

    # If all patterns are found, send a success email
    # note: -n is used to check if the string is not empty
    if [ -n "$proc" ]; then
        # If the pattern is found, send a success email
        echo "$proc"  | $MAIL $MAIL_OPTS "[DSTrader][prod] HealthCheck $date - Success" $MAIL_TO
        exit 0
    else
        # If the pattern is not found, send a failure email
        echo "Failure: Pattern not found for $date" | $MAIL $MAIL_OPTS "[DSTrader][prod] HealthCheck $date - Failure" $MAIL_TO
        exit 1
    fi
else
    # If no recent files are found, send a failure email
    echo "Failure: No files contain $date" | $MAIL $MAIL_OPTS "[DSTrader][prod] HealthCheck $date - Failure" $MAIL_TO
    exit 1
fi