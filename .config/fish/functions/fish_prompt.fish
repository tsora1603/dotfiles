function fish_prompt
    # Save command status for the right prompt
    set -g _pl_last_status $status

    # Colors
    set -l dir_bg brwhite
    set -l git_bg brblack
    set -l time_bg green

    # Powerline arrows
    set -l arrow_right \uE0B0
    set -l arrow_left \uE0B2

    # Transient prompt
    if contains -- --final-rendering $argv
        if test $_pl_last_status -eq 0
            set_color green
        else
            set_color red
        end

        printf '❱❰❱ '
        set_color normal
        return
    end

    # Directory segment
    set -l dir_text "  "(prompt_pwd)" "

    # Git segment (only inside repositories)
    set -l git_text ""
    set -l git_branch (fish_git_prompt '%s')

    if test -n "$git_branch"
        set git_text "  $git_branch "
    end

    # Time segment
    set -l time_text (date '+%I:%M %p')
    set -l clock_text " $time_text "

    # Calculate widths
    set -l dir_width (string length --visible -- "$dir_text")
    set -l git_width (string length --visible -- "$git_text")
    set -l clock_width (string length --visible -- "$clock_text")

    # Left: corner + arrow + directory + closing arrow
    set -l left_width (math "3 + $dir_width")

    if test -n "$git_text"
        set left_width (math "$left_width + $git_width + 1")
    end

    # Right: arrow + clock + arrow + corner
    set -l right_width (math "3 + $clock_width")

    # Reserve the final terminal column to avoid wrapping
    set -l dots_count (math "$COLUMNS - 1 - $left_width - $right_width")

    if test $dots_count -lt 0
        set dots_count 0
    end

    # ── TOP LINE ──
    set_color normal
    printf '\n┌'

    # Directory
    set_color $dir_bg
    printf '%s' $arrow_left

    set_color black --background $dir_bg
    printf '%s' "$dir_text"

    if test -n "$git_text"
        # Transition into Git
        set_color $dir_bg --background $git_bg
        printf '%s' $arrow_right

        # Git branch
        set_color black --background $git_bg
        printf '%s' "$git_text"

        # Close Git segment
        set_color $git_bg --background normal
        printf '%s' $arrow_right
    else
        # Close directory segment
        set_color $dir_bg --background normal
        printf '%s' $arrow_right
    end

    # Dotted separator (no gray background)
    set_color normal
    set_color brblack

    if test $dots_count -gt 0
        printf '%s' (string repeat -n $dots_count '·')
    end

    # Clock
    set_color $time_bg --background normal
    printf '%s' $arrow_left

    set_color black --background $time_bg
    printf '%s' "$clock_text"

    # Close clock segment
    set_color $time_bg --background normal
    printf '%s' $arrow_right

    # Upper-right corner
    set_color green
    printf '┐\n'

    # ── BOTTOM LINE ──
    set_color normal
    printf '└❱❰▸°❱ '

    set_color normal
end