defmodule BikeBrigade.RateLimiter do
  @moduledoc """
  Leaky-bucket request limits and exponential backoff state in ETS.

  Callers read and write the table directly, so a request never waits on this
  process. The process only owns the table and deletes expired entries.

  Counters live on each node, so with N nodes a client may get up to N times
  the limit.
  """

  use GenServer

  alias BikeBrigade.Backoff
  alias BikeBrigade.LeakyBucket

  @table __MODULE__
  @sweep_every :timer.minutes(1)

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Adds one request at `now_ms` to `key`'s `BikeBrigade.LeakyBucket`, which holds
  `limit` requests and drains `limit` every `window_ms`.

  Returns how many ms until one more request fits when the bucket is full.
  """
  @spec hit(term(), pos_integer(), pos_integer(), integer()) ::
          :ok | {:error, {:wait, pos_integer()}}
  def hit(key, limit, window_ms, now_ms) do
    bucket_key = {:bucket, digest(key)}
    stored = lookup(bucket_key)

    case LeakyBucket.add(to_bucket(stored), now_ms, limit, window_ms) do
      {:ok, next} ->
        if swap(stored, from_bucket(bucket_key, next, limit)),
          do: :ok,
          else: hit(key, limit, window_ms, now_ms)

      {:error, {:wait, _ms}} = error ->
        error
    end
  end

  @doc "How many ms until `hit/4` would let one more request through, without adding one"
  @spec hit_wait(term(), pos_integer(), pos_integer(), integer()) :: non_neg_integer()
  def hit_wait(key, limit, window_ms, now_ms) do
    case LeakyBucket.add(to_bucket(lookup({:bucket, digest(key)})), now_ms, limit, window_ms) do
      {:ok, _next} -> 0
      {:error, {:wait, wait_ms}} -> wait_ms
    end
  end

  @doc """
  Records an attempt for `key` at `now_ms` if `BikeBrigade.Backoff` allows it.

  Returns how long to wait otherwise.
  """
  @spec backoff(term(), integer(), Backoff.opts()) :: :ok | {:error, {:wait, pos_integer()}}
  def backoff(key, now_ms, opts) do
    backoff_key = {:backoff, digest(key)}
    stored = lookup(backoff_key)

    case Backoff.attempt(to_backoff(stored), now_ms, opts) do
      {:ok, next} ->
        if swap(stored, from_backoff(backoff_key, next)),
          do: :ok,
          else: backoff(key, now_ms, opts)

      {:error, {:wait, _ms}} = error ->
        error
    end
  end

  @doc "How many ms until `backoff/3` would allow an attempt, without recording one"
  @spec backoff_wait(term(), integer(), Backoff.opts()) :: non_neg_integer()
  def backoff_wait(key, now_ms, opts) do
    case Backoff.attempt(to_backoff(lookup({:backoff, digest(key)})), now_ms, opts) do
      {:ok, _next} -> 0
      {:error, {:wait, wait_ms}} -> wait_ms
    end
  end

  @doc "Deletes every bucket that drained and every backoff state that reset at or before `now_ms`"
  @spec delete_expired(integer()) :: non_neg_integer()
  def delete_expired(now_ms) do
    :ets.select_delete(@table, [{{:_, :_, :_, :"$1"}, [{:"=<", :"$1", now_ms}], [true]}])
  end

  # Keys can come from request params, so store a fixed-size digest rather than the value
  defp digest(key), do: :crypto.hash(:sha256, :erlang.term_to_binary(key))

  defp lookup(key) do
    case :ets.lookup(@table, key) do
      [] -> nil
      [object] -> object
    end
  end

  defp to_bucket(nil), do: nil

  defp to_bucket({_key, level, updated_at, _empty_at}),
    do: %LeakyBucket{level: level, updated_at: updated_at}

  defp from_bucket(key, %LeakyBucket{} = b, limit),
    do: {key, b.level, b.updated_at, LeakyBucket.empty_at(b, limit)}

  defp to_backoff(nil), do: nil

  defp to_backoff({_key, attempts, allowed_at, expires_at}),
    do: %Backoff{attempts: attempts, allowed_at: allowed_at, expires_at: expires_at}

  defp from_backoff(key, %Backoff{} = b), do: {key, b.attempts, b.allowed_at, b.expires_at}

  # Compare-and-swap, so two concurrent requests can't both pass on the same state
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
