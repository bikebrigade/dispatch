defmodule BikeBrigade.FeatureFlags do
  @moduledoc """
  Rolls a feature flag out to a percentage of riders or users.

  Run it locally with `mix feature_flags`, or in production, which has no Mix,
  with `BikeBrigade.Release.feature_flag/4` (see its docs).

  Buckets are deterministic per flag and ID, so raising the percentage keeps
  everyone who was already in. `0` turns the flag off for everyone; other
  percentages only turn it on, so individual opt-ins are kept.
  """

  alias BikeBrigade.{Accounts, Riders}
  alias BikeBrigade.Accounts.User
  alias BikeBrigade.Riders.Rider

  @percentages [0, 25, 50, 75, 100]

  def percentages, do: @percentages

  @doc """
  Sets `flag` for `percentage` of `:riders` or `:users`.

  Options:

    * `:skip_dispatchers` - for `:users`, leave dispatchers as they are, so the
      rollout only reaches riders who log in.

  Returns `{:ok, summary}` (a line describing what changed, including any
  records that failed to save) or `{:error, message}` when the arguments are
  invalid.
  """
  def rollout(target, flag, percentage, opts \\ [])

  def rollout(target, flag, percentage, opts) when percentage in @percentages do
    with {:ok, schema, records, update} <- target(target, opts),
         {:ok, flag} <- fetch_flag(schema, flag) do
      updates =
        case percentage do
          0 -> for r <- records, do: {r, false}
          100 -> for r <- records, do: {r, true}
          _ -> for r <- records, opt_in(flag, r.id, percentage / 100), do: {r, true}
        end

      failures =
        for {record, value} <- updates,
            {:error, changeset} <- [update.(record, %{flags: %{flag => value}})] do
          "Could not update #{record.id}: #{inspect(changeset.errors)}"
        end

      summary = "Updated #{flag} for #{length(updates)} of #{length(records)}"
      {:ok, Enum.join([summary | failures], "\n")}
    end
  end

  def rollout(_target, _flag, percentage, _opts) do
    {:error,
     "Percentage must be one of #{Enum.join(@percentages, ", ")}, not #{inspect(percentage)}"}
  end

  defp target(:users, opts) do
    users =
      if opts[:skip_dispatchers],
        do: Enum.reject(Accounts.list_users(), & &1.is_dispatcher),
        else: Accounts.list_users()

    {:ok, User.Flags, users, &Accounts.update_user_as_admin/2}
  end

  defp target(:riders, _opts),
    do: {:ok, Rider.Flags, Riders.list_riders(), &Riders.update_rider/2}

  defp target(other, _opts),
    do: {:error, "Target must be :users or :riders, not #{inspect(other)}"}

  # Only flags defined on the schema can be set; anything else would be silently dropped.
  defp fetch_flag(schema, name) do
    flags = schema.__schema__(:fields)

    case Enum.find(flags, &(Atom.to_string(&1) == to_string(name))) do
      nil -> {:error, "Unknown flag #{inspect(name)}. Known flags: #{Enum.join(flags, ", ")}"}
      flag -> {:ok, flag}
    end
  end

  @doc "Whether the record with `id` falls in the first `fraction` (0 to 1) of `flag`'s buckets."
  def opt_in(flag, id, fraction) do
    <<x::8, _::bitstring>> = :crypto.hash(:sha, "#{flag}-#{id}")

    x < 255 * fraction
  end
end
