defmodule BikeBrigadeWeb.Plugs.RateLimit do
  @moduledoc """
  Limits how often one key can make a request.

      plug RateLimit,
           [
             name: :magic_link_ip,
             limit: 20,
             window: :timer.minutes(15),
             key: &RateLimit.client_ip/1,
             on_reject: &__MODULE__.too_many_attempts/2
           ]
           when action == :create

  Each key gets a leaky bucket (`BikeBrigade.LeakyBucket`): `limit` requests
  can come at once, then one more every `window / limit` ms.

  `key` gets the conn and returns the value to count requests by, or nil to
  skip counting. Over the limit, `on_reject` gets the conn and how many ms until
  one more request fits, and returns the response; the plug halts it.
  """

  @behaviour Plug

  import Plug.Conn

  require Logger

  alias BikeBrigade.RateLimiter

  @impl Plug
  def init(opts) do
    %{
      name: Keyword.fetch!(opts, :name),
      limit: Keyword.fetch!(opts, :limit),
      window: Keyword.fetch!(opts, :window),
      key: Keyword.fetch!(opts, :key),
      on_reject: Keyword.fetch!(opts, :on_reject)
    }
  end

  @impl Plug
  def call(conn, opts) do
    case opts.key.(conn) do
      nil ->
        conn

      key ->
        now = System.system_time(:millisecond)

        case RateLimiter.hit({opts.name, key}, opts.limit, opts.window, now) do
          :ok ->
            conn

          {:error, {:wait, wait_ms}} ->
            Logger.warning("Rate limit #{opts.name} reached")
            conn |> opts.on_reject.(wait_ms) |> halt()
        end
    end
  end

  @doc """
  How many ms until a request like `conn` would fit, without counting it: 0
  if it would fit now or isn't counted. Takes the options `init/1` takes.
  """
  @spec wait(Plug.Conn.t(), keyword(), integer()) :: non_neg_integer()
  def wait(conn, opts, now_ms) do
    case Keyword.fetch!(opts, :key).(conn) do
      nil ->
        0

      key ->
        limit = Keyword.fetch!(opts, :limit)
        window = Keyword.fetch!(opts, :window)
        RateLimiter.hit_wait({Keyword.fetch!(opts, :name), key}, limit, window, now_ms)
    end
  end

  @doc """
  The address the request came from, with IPv6 cut to its /64 because one
  subscriber usually holds a whole /64. Fly's proxy puts the address in
  `fly-client-ip`, replacing any value the client sent, because `remote_ip` is
  the proxy's own.
  """
  @spec client_ip(Plug.Conn.t()) :: :inet.ip_address() | String.t()
  def client_ip(conn) do
    case get_req_header(conn, "fly-client-ip") do
      [header | _] ->
        case :inet.parse_address(String.to_charlist(header)) do
          {:ok, address} -> network(address)
          {:error, :einval} -> header
        end

      [] ->
        network(conn.remote_ip)
    end
  end

  # An IPv4 client reaching an IPv6 socket shows up as ::ffff:a.b.c.d; without
  # this every IPv4 client would share the /64 0:0:0:0
  defp network({0, 0, 0, 0, 0, 0xFFFF, ab, cd}),
    do: {div(ab, 256), rem(ab, 256), div(cd, 256), rem(cd, 256)}

  defp network({a, b, c, d, _, _, _, _}), do: {a, b, c, d}
  defp network({_, _, _, _} = ipv4), do: ipv4
end
