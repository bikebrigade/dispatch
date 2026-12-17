defmodule BikeBrigade.Backoff do
  @moduledoc """
  Exponential backoff between attempts on one key.

  The first `free` attempts go through without a wait. After that each allowed
  attempt doubles the wait before the next one, starting at `base` ms and
  capped at `max` ms. Refused attempts don't grow the wait. The count starts
  over once `reset` ms pass after the last allowed attempt.
  """

  @enforce_keys [:attempts, :allowed_at, :expires_at]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          attempts: pos_integer(),
          allowed_at: integer(),
          expires_at: integer()
        }

  @type opts :: %{
          free: pos_integer(),
          base: pos_integer(),
          max: pos_integer(),
          reset: pos_integer()
        }

  @doc "Decides whether an attempt at `now_ms` may go ahead, given the key's state so far"
  @spec attempt(t() | nil, integer(), opts()) :: {:ok, t()} | {:error, {:wait, pos_integer()}}
  def attempt(state, now_ms, opts)

  def attempt(%__MODULE__{allowed_at: allowed_at, expires_at: expires_at}, now_ms, _opts)
      when now_ms < allowed_at and now_ms < expires_at,
      do: {:error, {:wait, allowed_at - now_ms}}

  def attempt(%__MODULE__{attempts: attempts, expires_at: expires_at}, now_ms, opts)
      when now_ms < expires_at,
      do: {:ok, allow(attempts + 1, now_ms, opts)}

  def attempt(%__MODULE__{}, now_ms, opts), do: {:ok, allow(1, now_ms, opts)}
  def attempt(nil, now_ms, opts), do: {:ok, allow(1, now_ms, opts)}

  defp allow(attempts, now_ms, opts) do
    %__MODULE__{
      attempts: attempts,
      allowed_at: now_ms + wait_after(attempts, opts),
      expires_at: now_ms + opts.reset
    }
  end

  defp wait_after(attempts, %{free: free}) when attempts < free, do: 0

  defp wait_after(attempts, %{free: free, base: base, max: max}),
    do: min(base * Integer.pow(2, attempts - free), max)
end
