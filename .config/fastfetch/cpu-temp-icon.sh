#!/bin/bash

CPU=$(grep -m1 'model name' /proc/cpuinfo |
    cut -d: -f2 |
    sed 's/^[[:space:]]*//; s/ [0-9]*-Core Processor//')

TEMP=$(sensors 'k10temp-*' 2>/dev/null |
    awk '/^Tctl:/ {gsub(/[^0-9.]/, "", $2); print int($2); exit}')

if [[ ! "$TEMP" =~ ^[0-9]+$ ]]; then
    printf '%s \e[38;2;163;154;139m N/A\e[0m\n' "$CPU"
    exit 0
fi

if   [ "$TEMP" -ge 85 ]; then icon=""; color="179;77;69"
elif [ "$TEMP" -ge 70 ]; then icon=""; color="181;104;48"
elif [ "$TEMP" -ge 50 ]; then icon=""; color="137;112;57"
elif [ "$TEMP" -ge 35 ]; then icon=""; color="101;123;53"
else                          icon=""; color="57;124;121"
fi

printf '%s \e[38;2;%sm%s %s°C\e[0m\n' "$CPU" "$color" "$icon" "$TEMP"