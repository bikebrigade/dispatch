defmodule Mix.Tasks.FeatureFlags do
  use Mix.Task

  alias BikeBrigade.FeatureFlags

  @requirements ["app.start"]
  @shortdoc "Opt riders or users into a feature flag"

  @moduledoc """
  Rolls a feature flag out to a percentage of riders or users.

      mix feature_flags <rider_flag> <0|25|50|75|100>
      mix feature_flags users <user_flag> <0|25|50|75|100> [--skip-dispatchers]

  `--skip-dispatchers` leaves dispatchers as they are, so a user flag only
  reaches riders who log in. See `BikeBrigade.FeatureFlags` for how buckets
  work, and `BikeBrigade.Release.feature_flag/4` to run this in production.
  """

  @impl Mix.Task
  def run(args) do
    {opts, args} = OptionParser.parse!(args, strict: [skip_dispatchers: :boolean])

    result =
      case args do
        ["users", flag, percentage] -> rollout(:users, flag, percentage, opts)
        [flag, percentage] -> rollout(:riders, flag, percentage, opts)
        _ -> {:error, "Usage:\n\n" <> @moduledoc}
      end

    case result do
      {:ok, summary} -> Mix.shell().info(summary)
      {:error, message} -> Mix.shell().error(message)
    end
  end

  # A percentage that isn't a whole number goes through as a string, which rollout rejects.
  defp rollout(target, flag, percentage, opts) do
    percentage =
      case Integer.parse(percentage) do
        {integer, ""} -> integer
        _ -> percentage
      end

    FeatureFlags.rollout(target, flag, percentage, opts)
  end
end
