defmodule BikeBrigade.LeakyBucket do
  @moduledoc """
  A leaky bucket that holds up to `limit` requests and drains `limit` requests
  every `window` ms, at a steady rate.

  A burst of `limit` requests goes through at once; after that requests go
  through only as fast as the bucket drains, one every `window / limit` ms.
  Refused requests don't fill the bucket.

  To stay in integers, a request adds `window` to the level, the level drains
  by `limit` each ms, and the bucket holds `limit * window`.
  """

  @enforce_keys [:level, :updated_at]
  defstruct @enforce_keys

  @type t :: %__MODULE__{level: non_neg_integer(), updated_at: integer()}

  @doc """
  Adds a request at `now_ms` to the bucket, or refuses it if the bucket would
  overflow, saying how many ms until one more request fits.
  """
  @spec add(t() | nil, integer(), pos_integer(), pos_integer()) ::
          {:ok, t()} | {:error, {:wait, pos_integer()}}
  def add(bucket, now_ms, limit, window_ms) do
    level = drained_level(bucket, now_ms, limit) + window_ms
    overflow = level - limit * window_ms

    if overflow <= 0,
      do: {:ok, %__MODULE__{level: level, updated_at: latest(bucket, now_ms)}},
      else: {:error, {:wait, div(overflow + limit - 1, limit)}}
  end

  @doc "When the bucket will have drained completely, if nothing more is added"
  @spec empty_at(t(), pos_integer()) :: integer()
  def empty_at(%__MODULE__{level: level, updated_at: updated_at}, limit),
    do: updated_at + div(level + limit - 1, limit)

  # A request stamped before the last one (a paused request, or a clock that
  # stepped back) mustn't move the clock back, or the next request drains twice
  defp latest(nil, now_ms), do: now_ms
  defp latest(%__MODULE__{updated_at: updated_at}, now_ms), do: max(updated_at, now_ms)

  defp drained_level(nil, _now_ms, _limit), do: 0

  defp drained_level(%__MODULE__{level: level, updated_at: updated_at}, now_ms, limit),
    do: max(level - max(now_ms - updated_at, 0) * limit, 0)
end
