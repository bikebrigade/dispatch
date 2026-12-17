defmodule BikeBrigade.RateLimiter do
  @moduledoc """
  Fixed-window request counters and exponential backoff state in ETS.

  Callers read and write the table directly, so a request never waits on this
  process. The process only owns the table and deletes expired entries.

  Counters live on each node, so with N nodes a client may get up to N times
  the limit.
  """

  use GenServer

  alias BikeBrigade.Backoff

  @table __MODULE__
  @sweep_every :timer.minutes(1)

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Counts one request for `key` in the window containing `now_ms`.

  Returns `{:error, :rate_limited}` once the window holds more than `limit` requests.
  """
  @spec hit(term(), pos_integer(), pos_integer(), integer()) :: :ok | {:error, :rate_limited}
  def hit(key, limit, window_ms, now_ms) do
    window_start = now_ms - rem(now_ms, window_ms)
    bucket = {:window, digest(key), window_start}

    count =
      :ets.update_counter(@table, bucket, {2, 1}, {bucket, 0, window_start + window_ms})

    if count <= limit, do: :ok, else: {:error, :rate_limited}
  end

  @doc """
  Records an attempt for `key` at `now_ms` if `BikeBrigade.Backoff` allows it.

  Returns how long to wait otherwise.
  """
  @spec backoff(term(), integer(), Backoff.opts()) :: :ok | {:error, {:wait, pos_integer()}}
  def backoff(key, now_ms, opts) do
    backoff_key = {:backoff, digest(key)}

    stored =
      case :ets.lookup(@table, backoff_key) do
        [] -> nil
        [object] -> object
      end

    case Backoff.attempt(to_backoff(stored), now_ms, opts) do
      {:ok, next} ->
        if swap(stored, from_backoff(backoff_key, next)),
          do: :ok,
          else: backoff(key, now_ms, opts)

      {:error, {:wait, _ms}} = error ->
        error
    end
  end

  @doc "Deletes every counter window and backoff state that ended at or before `now_ms`"
  @spec delete_expired(integer()) :: non_neg_integer()
  def delete_expired(now_ms) do
    :ets.select_delete(@table, [
      {{:_, :_, :"$1"}, [{:"=<", :"$1", now_ms}], [true]},
      {{:_, :_, :_, :"$1"}, [{:"=<", :"$1", now_ms}], [true]}
    ])
  end

  # Keys can come from request params, so store a fixed-size digest rather than the value
  defp digest(key), do: :crypto.hash(:sha256, :erlang.term_to_binary(key))

  defp to_backoff(nil), do: nil

  defp to_backoff({_key, attempts, allowed_at, expires_at}),
    do: %Backoff{attempts: attempts, allowed_at: allowed_at, expires_at: expires_at}

  defp from_backoff(key, %Backoff{} = b), do: {key, b.attempts, b.allowed_at, b.expires_at}

  # Compare-and-swap, so two concurrent attempts can't both pass on the same state
  defp swap(nil, new), do: :ets.insert_new(@table, new)

  defp swap(old, new),
    do: :ets.select_replace(@table, [{old, [], [{:const, new}]}]) == 1

  @impl GenServer
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    schedule_sweep()
    {:ok, nil}
  end

  @impl GenServer
  def handle_info(:sweep, state) do
    delete_expired(System.system_time(:millisecond))
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep(), do: Process.send_after(self(), :sweep, @sweep_every)
end
