defmodule BikeBrigade.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :bike_brigade

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  def migrate_data do
    load_app()

    for repo <- repos() do
      path = Ecto.Migrator.migrations_path(repo, "data_migrations")
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, path, :up, all: true))
    end
  end

  def rollback_data(repo, version) do
    load_app()

    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  Rolls a feature flag out to `percentage` (0, 25, 50, 75 or 100) of `:users`
  or `:riders`, like `mix feature_flags`. Pass `skip_dispatchers: true` to
  leave dispatchers out of a user flag. See `BikeBrigade.FeatureFlags`.

  Production has no Mix, so run it inside the live app with `rpc`:

      flyctl ssh console -C "/app/bin/bike_brigade rpc 'BikeBrigade.Release.feature_flag(:users, :signup_map, 25, skip_dispatchers: true)'"
  """
  def feature_flag(target, flag, percentage, opts \\ []) do
    case BikeBrigade.FeatureFlags.rollout(target, flag, percentage, opts) do
      {:ok, summary} ->
        IO.puts(summary)

      {:error, message} ->
        IO.puts(:stderr, message)
        :error
    end
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
