defmodule BikeBrigadeWeb.Plugs.RateLimit do
  @moduledoc """
  Limits how often one key can make a request.

      plug RateLimit,
           [
             name: :magic_link_ip,
             limit: 20,
             window: :timer.minutes(15),
             key: &RateLimit.client_ip/1,
             redirect_to: "/login/email"
           ]
           when action == :create

  `key` gets the conn and returns the value to count requests by, or nil to
  skip counting. Over the limit, the request is redirected to `redirect_to` with
  an error flash, so it needs a pipeline that fetches flash.
  """

  @behaviour Plug

  import Plug.Conn
  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]

  require Logger

  alias BikeBrigade.RateLimiter

  @impl Plug
  def init(opts) do
    %{
      name: Keyword.fetch!(opts, :name),
      limit: Keyword.fetch!(opts, :limit),
      window: Keyword.fetch!(opts, :window),
      key: Keyword.fetch!(opts, :key),
      redirect_to: Keyword.fetch!(opts, :redirect_to)
    }
  end

  @impl Plug
  def call(conn, opts) do
    case opts.key.(conn) do
      nil ->
        conn

      key ->
        now = System.system_time(:millisecond)

        # Keys come from request params, so store a fixed-size digest rather than the value
        digest = :crypto.hash(:sha256, :erlang.term_to_binary(key))

        case RateLimiter.hit({opts.name, digest}, opts.limit, opts.window, now) do
          :ok ->
            conn

          {:error, :rate_limited} ->
            Logger.warning("Rate limit #{opts.name} reached")
            reject(conn, opts.redirect_to)
        end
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

  defp network({a, b, c, d, _, _, _, _}), do: {a, b, c, d}
  defp network({_, _, _, _} = ipv4), do: ipv4

  defp reject(conn, redirect_to) do
    conn
    |> put_flash(:error, "Too many attempts. Please wait a few minutes and try again.")
    |> redirect(to: redirect_to)
    |> halt()
  end
end
