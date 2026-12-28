{
  pkgs,
  lib,
  config,
  ...
}:

let
  root = config.devenv.root;

  # A command that runs one of the scripts in scripts/
  script = file: description: {
    inherit description;
    exec = ''"$DEVENV_ROOT/scripts/${file}" "$@"'';
  };
in
{
  # https://devenv.sh/languages/
  languages.elixir = {
    enable = true;
    package = pkgs.beam.packages.erlang_29.elixir_1_20;
  };

  # https://devenv.sh/packages/
  packages =
    with pkgs;
    [
      git
      curl
      gnumake
      pkg-config
      nodejs
      yarn
      jq

      # Libraries native dependencies may compile or link against
      libxml2
      openssl
      zlib
      libiconv

      # Operations
      flyctl
      google-cloud-sdk
      google-cloud-sql-proxy
    ]
    ++ lib.optional stdenv.hostPlatform.isLinux inotify-tools;

  # https://devenv.sh/basics/
  env = {
    MIX_HOME = "${root}/.nix-mix";
    HEX_HOME = "${root}/.nix-hex";
    ERL_AFLAGS = "-kernel shell_history enabled";
    # see https://elixirforum.com/t/compilation-warnings-clause-cannot-match-in-mix-and-otp-tutorial/25114/4
    ERL_LIBS = "";
  };

  enterShell = ''
    export PATH="$DEVENV_ROOT/.nix-mix/bin:$DEVENV_ROOT/.nix-hex/bin:$DEVENV_ROOT/assets/node_modules/.bin:$PATH"
  '';

  # https://devenv.sh/services/
  # Start it with `devenv up -d` (or `devenv up` in the foreground).
  services.postgres = {
    enable = true;
    package = pkgs.postgresql_16;
    extensions = ext: [ ext.postgis ];
    listen_addresses = "127.0.0.1";
    port = 5432;
    # config/dev.exs and config/test.exs connect as postgres/postgres
    initialScript = ''
      CREATE ROLE postgres WITH LOGIN SUPERUSER PASSWORD 'postgres';
    '';
  };

  # https://devenv.sh/scripts/
  scripts = {
    server = script "server" "Start the Phoenix server with an IEx console";
    tests = script "test" "Run the tests (optionally path/to/test.exs:LINE)";
    fmt = script "format" "Format the code";
    lint-ui = script "lint_ui" "List hard-coded palette colours in templates";
    logs = script "logs" "Tail Fly logs: logs <prod|staging>";
    remote-console = script "remote_console" "SSH into a Fly machine: remote-console <prod|staging>";
    observer = script "observer" "Attach a local Observer to the Fly app (needs RELEASE_COOKIE)";
    deploy-staging = script "deploy_staging" "Force-push HEAD to the staging branch";
    restore-staging-db = script "restore_staging_db" "Replace the staging database with a copy of prod (destructive)";

    menu = {
      description = "List these commands";
      exec =
        let
          others = lib.filterAttrs (name: _: name != "menu") config.scripts;
          width = lib.foldl' lib.max 0 (map lib.stringLength (lib.attrNames others));
          line =
            name: s:
            "  ${name}${lib.fixedWidthString (width - lib.stringLength name) " " ""}  ${s.description}";
        in
        ''
          cat <<'EOF'
          Commands:
          ${lib.concatStringsSep "\n" (lib.mapAttrsToList line others)}

          Services:
            devenv up -d   Start Postgres in the background (`devenv down` stops it)
            psql           Connect to the local Postgres
          EOF
        '';
    };
  };
}
