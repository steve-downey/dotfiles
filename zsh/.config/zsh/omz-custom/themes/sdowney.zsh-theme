# Decide if we need to set titlebar text.
case $TERM in
  xterm*)
    PR_TITLEBAR=$'%{\e]0;%(!.-=*[ROOT]*=- | .)%n@%m:%~ | ${COLUMNS}x${LINES} | %y\a%}'
    ;;
  screen)
    PR_TITLEBAR=$'%{\e_screen \005 (\005t) | %(!.-=[ROOT]=- | .)%n@%m:%~ | ${COLUMNS}x${LINES} | %y\e\\%}'
    ;;
  *)
    PR_TITLEBAR=""
    ;;
esac

# Decide whether to set a screen title
if [[ "$TERM" = "screen" ]]; then
  PR_STITLE=$'%{\ekzsh\e\\%}'
else
  PR_STITLE=""
fi

if [ "$USERNAME" = "root" ]; then CARETCOLOR="red"; else CARETCOLOR="white"; fi

local return_code="%(?..%{$fg_bold[red]%}:( %?%{$reset_color%})"


#RPS1='${return_code} %D - %*'
RPS1=''

ZSH_THEME_GIT_PROMPT_PREFIX=" %{$fg_bold[magenta]%}("
ZSH_THEME_GIT_PROMPT_SUFFIX="%{$fg_bold[magenta]%})%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_DIRTY="%{$fg_bold[red]%} ±"
ZSH_THEME_GIT_PROMPT_UNTRACKED="%{$fg[cyan]%} ?"
ZSH_THEME_GIT_PROMPT_CLEAN="%{$fg_bold[red]%} ♥"

ZSH_THEME_VIRTUALENV_PREFIX="("
ZSH_THEME_VIRTUALENV_SUFFIX=")"

# Wrong-environment guard. A host whose real work happens inside a distrobox
# names that box in DOTFILES_DISTROBOX (set in hosts/<host>.zsh). Every prompt
# drawn anywhere else -- the bare VM, or a different box -- leads with a red
# banner, so a new shell that came up outside the box is noticed before
# anything gets installed into the wrong system. Distrobox sets CONTAINER_ID
# to the box's name inside it. Hosts without DOTFILES_DISTROBOX see nothing.
_dotfiles_box_warning() {
  [[ -n ${DOTFILES_DISTROBOX-} ]] || return 0
  [[ ${CONTAINER_ID-} == $DOTFILES_DISTROBOX ]] && return 0
  print -rn -- "%{$fg_bold[white]$bg[red]%} ${CONTAINER_ID:-HOST} -- not in $DOTFILES_DISTROBOX %{$reset_color%} "
}

# No backslash-newline continuations: inside single quotes they stay literal
# newlines in PS1, and ghostty's shell integration plants an OSC 133;A
# (fresh-line) mark after every newline, which breaks the line wherever the
# cursor isn't at column 0 -- e.g. after a venv's "(name) " prefix.
PROMPT='${PR_SET_CHARSET}${PR_STITLE}${(e)PR_TITLEBAR}'
PROMPT+='$(_dotfiles_box_warning)'
PROMPT+='$(virtualenv_prompt_info)'
PROMPT+='%{$fg_bold[cyan]%}%n%{$reset_color%}%{$fg[yellow]%}@%{$reset_color%}%{$fg_bold[blue]%}%m%{$reset_color%}:%{${fg_bold[green]}%}%~%{$reset_color%}$(git_prompt_info)
%{${fg[$CARETCOLOR]}%}%(!.#.$) %{${reset_color}%}'
