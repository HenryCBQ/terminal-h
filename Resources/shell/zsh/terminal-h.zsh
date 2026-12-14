typeset -g _th_prompt_file=$TERMINAL_H_PROMPT_FILE
builtin unset TERMINAL_H_PROMPT_FILE
typeset -g _th_marker='%(?.%F{2}.%F{1})❯%f '
typeset -g _th_user_ps1=''

_th_precmd() {
    builtin local -i th_status=$1
    if [[ -n ${_ghostty_marked_ps1+x} && $PS1 == $_ghostty_marked_ps1 ]]; then
        [[ $_ghostty_saved_ps1 != $_th_marker ]] && _th_user_ps1=$_ghostty_saved_ps1
    elif [[ $PS1 != $_th_marker ]]; then
        _th_user_ps1=$PS1
    fi
    if [[ -n $_th_user_ps1 ]]; then
        builtin local rendered
        rendered=$( (exit $th_status); builtin print -rP -- "$_th_user_ps1" 2>/dev/null )
        builtin print -rn -- "$rendered" >| "$_th_prompt_file" 2>/dev/null
    fi
    PS1=$_th_marker
    return $th_status
}

_th_install() {
    builtin local -i th_status=$?
    precmd_functions=(${precmd_functions:#_th_install})
    if (( $+functions[_ghostty_precmd] )); then
        functions[_ghostty_precmd]="_th_precmd \$?; ${functions[_ghostty_precmd]}"
        _ghostty_state=0
        _ghostty_precmd
    else
        precmd_functions+=(_th_precmd)
        _th_precmd $th_status
    fi
}

builtin typeset -ag precmd_functions
precmd_functions+=(_th_install)
