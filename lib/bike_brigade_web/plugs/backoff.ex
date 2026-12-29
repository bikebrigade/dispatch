defmodule BikeBrigadeWeb.Plugs.Backoff do
  @moduledoc """
  Makes repeated requests for one key wait longer and longer, using
  `BikeBrigade.Backoff`.

      plug Backoff,
           [
             name: :login_phone,
             key: &__MODULE__.phone_key/1,
             free: 3,
             base: :timer.seconds(2),
             max: :timer.minutes(1),
             reset: :timer.minutes(15),
             on_reject: &__MODULE__.too_many_attempts/2
           ]
           when action == :login

  `key` gets the conn and returns the value to back off on, or nil to skip.
  For a request that comes too soon, `on_reject` gets the conn and how many ms
  to wait, and returns the response; the plug halts it.
  """

  @behaviour Plug

  import Plug.Conn

  require Logger

  alias BikeBrigade.RateLimiter

  @impl Plug
  def init(opts) do
    %{
      name: Keyword.fetch!(opts, :name),
      key: Keyword.fetch!(opts, :key),
      on_reject: Keyword.fetch!(opts, :on_reject),
      backoff: backoff_opts(opts)
    }
  end

  @impl Plug
  def call(conn, opts) do
    case opts.key.(conn) do
      nil ->
        conn

      key ->
        now = System.system_time(:millisecond)

        case RateLimiter.backoff({opts.name, key}, now, opts.backoff) do
          :ok ->
            conn

          {:error, {:wait, wait_ms}} ->
            Logger.warning("Backoff #{opts.name} made a request wait")
            conn |> opts.on_reject.(wait_ms) |> halt()
        end
    end
  end

  @doc """
  How many ms until a request like `conn` may go ahead, without recording it:
  0 if it may go now or isn't counted. Takes the options `init/1` takes.
  """
  @spec wait(Plug.Conn.t(), keyword(), integer()) :: non_neg_integer()
  def wait(conn, opts, now_ms) do
    case Keyword.fetch!(opts, :key).(conn) do
      nil ->
        0

      key ->
        name = Keyword.fetch!(opts, :name)
        RateLimiter.backoff_wait({name, key}, now_ms, backoff_opts(opts))
    end
  end

  defp backoff_opts(opts) do
    %{
      free: Keyword.fetch!(opts, :free),
      base: Keyword.fetch!(opts, :base),
      max: Keyword.fetch!(opts, :max),
      reset: Keyword.fetch!(opts, :reset)
    }
  end
end
