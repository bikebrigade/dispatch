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
             redirect_to: "/login"
           ]
           when action == :login

  `key` gets the conn and returns the value to back off on, or nil to skip.
  A request that comes too soon is redirected to `redirect_to` with an error
  flash saying how long to wait, so it needs a pipeline that fetches flash.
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
      key: Keyword.fetch!(opts, :key),
      redirect_to: Keyword.fetch!(opts, :redirect_to),
      backoff: %{
        free: Keyword.fetch!(opts, :free),
        base: Keyword.fetch!(opts, :base),
        max: Keyword.fetch!(opts, :max),
        reset: Keyword.fetch!(opts, :reset)
      }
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
            reject(conn, opts.redirect_to, wait_ms)
        end
    end
  end

  defp reject(conn, redirect_to, wait_ms) do
    conn
    |> put_flash(:error, "Too many attempts. Please wait #{wait_text(wait_ms)} and try again.")
    |> redirect(to: redirect_to)
    |> halt()
  end

  defp wait_text(wait_ms) when wait_ms <= 1000, do: "a second"
  defp wait_text(wait_ms), do: "#{div(wait_ms + 999, 1000)} seconds"
end
