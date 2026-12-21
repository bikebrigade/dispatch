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

  @doc "Adds a request at `now_ms` to the bucket, or refuses it if the bucket would overflow"
  @spec add(t() | nil, integer(), pos_integer(), pos_integer()) :: {:ok, t()} | {:error, :full}
  def add(bucket, now_ms, limit, window_ms) do
    level = drained_level(bucket, now_ms, limit) + window_ms

    if level <= limit * window_ms,
      do: {:ok, %__MODULE__{level: level, updated_at: now_ms}},
      else: {:error, :full}
  end

  @doc "When the bucket will have drained completely, if nothing more is added"
  @spec empty_at(t(), pos_integer()) :: integer()
  def empty_at(%__MODULE__{level: level, updated_at: updated_at}, limit),
    do: updated_at + div(level + limit - 1, limit)

  defp drained_level(nil, _now_ms, _limit), do: 0

  # max/2 on elapsed: a clock that steps back mustn't refill the bucket
  defp drained_level(%__MODULE__{level: level, updated_at: updated_at}, now_ms, limit),
    do: max(level - max(now_ms - updated_at, 0) * limit, 0)
end
