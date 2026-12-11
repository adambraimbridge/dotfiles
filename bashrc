# Shell settings shared by every machine. Each machine's own ~/.bashrc loads this file
# with one line at its end, which ./install adds, so the distribution's defaults stay.

case $- in *i*) ;; *) return ;; esac

# Keep a long history.
HISTSIZE=50000
HISTFILESIZE=50000

# The robbyrussell prompt from oh-my-zsh: the arrow turns red after a failed command,
# then the folder, and git:(branch) with a yellow cross while anything is uncommitted.
__robbyrussell_prompt() {
  local status=$? arrow git="" branch=""
  if [ "$status" -eq 0 ]; then arrow='\[\e[1;32m\]➜'; else arrow='\[\e[1;31m\]➜'; fi
  if command -v git >/dev/null; then
    branch=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null)
  fi
  if [ -n "$branch" ]; then
    git=" \[\e[1;34m\]git:(\[\e[0;31m\]$branch"
    if [ -n "$(git status --porcelain 2>/dev/null | head -1)" ]; then
      git+="\[\e[0;34m\]) \[\e[0;33m\]✗"
    else
      git+="\[\e[0;34m\])"
    fi
    git+='\[\e[0m\]'
  fi
  PS1="\[\e]0;\u@\h: \w\a\]$arrow  \[\e[0;36m\]\W\[\e[0m\]$git "
}
case ";$PROMPT_COMMAND;" in
  *";__robbyrussell_prompt;"*) ;;
  *) PROMPT_COMMAND="__robbyrussell_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac
