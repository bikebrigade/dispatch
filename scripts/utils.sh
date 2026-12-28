# Runs a command inside the devenv shell, entering it first if needed
wrap_nix_shell () {
  command="$1"
  if [ -z "$DEVENV_ROOT" ]; then
    devenv shell bash -c "$command"
  else
    $command
  fi
}
