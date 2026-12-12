'builtin' 'source' '--' "$TERMINAL_H_GHOSTTY_ZDOTDIR/.zshenv"
'builtin' 'unset' 'TERMINAL_H_GHOSTTY_ZDOTDIR'
if [[ -o 'interactive' && -n "$TERMINAL_H_PROMPT_FILE" ]]; then
    'builtin' 'source' '--' "${${(%):-%x}:A:h}/terminal-h.zsh"
fi
