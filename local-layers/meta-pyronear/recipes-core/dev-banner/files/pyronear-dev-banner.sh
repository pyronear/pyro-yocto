# Sourced by /etc/profile at every login shell (console and SSH).
# Installed only in pyronear-image-dev.

# Bold red, only on a terminal, so that redirected output stays plain text.
if [ -t 1 ]; then
    red=$(printf '\033[1;31m')
    reset=$(printf '\033[0m')
else
    red=
    reset=
fi

cat <<BANNER
${red}
  ###################################################
  #            PYRONEAR DEVELOPMENT IMAGE           #
  #                                                 #
  #              Trusted network only.              #
  #   NEVER use this image on a deployed station.   #
  ###################################################
${reset}
BANNER

unset red reset
