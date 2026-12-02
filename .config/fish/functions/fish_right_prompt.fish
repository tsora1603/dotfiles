function fish_right_prompt
    # Hide right prompt during transient rendering
    if contains -- --final-rendering $argv
        return
    end

    # Read status saved by fish_prompt
    set -l last_status 0

    if set -q _pl_last_status
        set last_status $_pl_last_status
    end

    # Command duration in milliseconds
    set -l duration 0

    if set -q CMD_DURATION
        set duration $CMD_DURATION
    end

    # ── STATUS ──
    if test "$last_status" -eq 0
        set_color green
        printf '{✓}'
    else
        set_color red
        printf '{✗} %s' "$last_status"
    end

    # ── DURATION ──
    if test "$duration" -ge 1000
        set -l seconds (math --scale=1 "$duration / 1000")

        set_color brgrey
        printf ' took {%s}s' "$seconds"
    end

    # ── BOTTOM-RIGHT CORNER ──
    set_color green
    printf '┘'

    # One trailing space aligns this corner with
    # the upper-right corner (column COLUMNS - 1)
    set_color normal
    printf ' '
end