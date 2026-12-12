[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"

# Rex clients connecting over ssh run `rex` in a non-interactive shell, which reads only this file.
rex_bin="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
[[ -d $rex_bin && ":$PATH:" != *":$rex_bin:"* ]] && export PATH="$rex_bin:$PATH"
unset rex_bin
