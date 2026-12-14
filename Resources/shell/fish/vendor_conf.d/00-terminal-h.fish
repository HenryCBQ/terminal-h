if set -q TERMINAL_H_FISH_XDG_DIR
    set --local dirs (string split : -- "$XDG_DATA_DIRS")
    if set --local index (contains --index -- "$TERMINAL_H_FISH_XDG_DIR" $dirs)
        set --erase dirs[$index]
    end
    if set -q dirs[1]
        set --global --export XDG_DATA_DIRS (string join : -- $dirs)
    else
        set --erase --global XDG_DATA_DIRS
    end
    set --erase TERMINAL_H_FISH_XDG_DIR
end

if status --is-interactive; and set -q TERMINAL_H_PROMPT_FILE
    set --global __th_prompt_file $TERMINAL_H_PROMPT_FILE
    set --erase TERMINAL_H_PROMPT_FILE
    set --global __th_last_status 0

    function __th_return
        return $argv[1]
    end

    function __th_render_prompt --on-event fish_prompt
        set --local th_status $status
        if not functions -q __th_user_prompt
            if functions -q fish_prompt
                functions --copy fish_prompt __th_user_prompt
            else
                function __th_user_prompt
                end
            end
            functions --erase fish_prompt
            function fish_prompt
                if test "$__th_last_status" = 0
                    set_color green
                else
                    set_color red
                end
                printf '❯ '
                set_color normal
            end
        end
        set --global __th_last_status $th_status
        __th_return $th_status
        __th_user_prompt >$__th_prompt_file 2>/dev/null
    end
end
