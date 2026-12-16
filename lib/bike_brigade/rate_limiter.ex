defmodule BikeBrigade.RateLimiter do
  @moduledoc """
  Fixed-window request counters in ETS.

  Callers read and write the table directly, so a hit never waits on this
  process. The process only owns the table and deletes expired windows.

  Counters live on each node, so with N nodes a client may get up to N times
  the limit.
  """

  use GenServer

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
    bucket = {key, window_start}

    count =
      :ets.update_counter(@table, bucket, {2, 1}, {bucket, 0, window_start + window_ms})

    if count <= limit, do: :ok, else: {:error, :rate_limited}
  end

  @doc "Deletes every window that ended at or before `now_ms`"
  @spec delete_expired(integer()) :: non_neg_integer()
  def delete_expired(now_ms) do
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now_ms}], [true]}])
  end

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
