if [ -n "$TERMINAL_H_GHOSTTY_BASH" ]; then
    _th_ghostty_bash=$TERMINAL_H_GHOSTTY_BASH
    builtin unset TERMINAL_H_GHOSTTY_BASH
    builtin source "$_th_ghostty_bash"
    builtin unset _th_ghostty_bash
fi

if [[ $- == *i* && -n "$TERMINAL_H_PROMPT_FILE" ]] &&
    (( BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 4) )) &&
    builtin declare -F __ghostty_precmd >/dev/null; then
    _th_prompt_file=$TERMINAL_H_PROMPT_FILE
    builtin export -n TERMINAL_H_PROMPT_FILE
    builtin unset TERMINAL_H_PROMPT_FILE
    _th_ok='\[\e[32m\]❯\[\e[0m\] '
    _th_fail='\[\e[31m\]❯\[\e[0m\] '
    _th_user_ps1=''

    _th_return() { builtin return "$1"; }

    _th_precmd() {
        builtin local ret=$1
        if [[ $PS1 == "$_th_ok" || $PS1 == "$_th_fail" ]]; then
            :
        elif [[ $PS1 == *"$_th_ok"* || $PS1 == *"$_th_fail"* ]]; then
            builtin return 0
        else
            _th_user_ps1=$PS1
        fi
        if [[ -n $_th_user_ps1 ]]; then
            builtin local rendered
            _th_return "$ret"
            rendered=${_th_user_ps1@P}
            rendered=${rendered//[$'\001\002']/}
            builtin printf '%s' "$rendered" 2>/dev/null >|"$_th_prompt_file"
        fi
        if (( ret == 0 )); then PS1=$_th_ok; else PS1=$_th_fail; fi
    }

    _th_definition=$(builtin declare -f __ghostty_precmd)
    builtin eval "_th_ghostty_precmd${_th_definition#__ghostty_precmd}"
    builtin unset _th_definition

    __ghostty_precmd() {
        builtin local ret="${1:-$?}"
        _th_precmd "$ret"
        _th_ghostty_precmd "$ret"
    }
fi
