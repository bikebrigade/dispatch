defmodule BikeBrigadeWeb.Plugs.RateLimitTest do
  use ExUnit.Case, async: true

  import Plug.Test, only: [conn: 2]
  import Plug.Conn, only: [put_req_header: 3]

  alias BikeBrigadeWeb.Plugs.RateLimit

  defp client_ip(header) do
    conn(:post, "/login")
    |> put_req_header("fly-client-ip", header)
    |> RateLimit.client_ip()
  end

  test "counts IPv6 clients by their /64" do
    assert client_ip("2001:db8:1:2:aaaa::1") == client_ip("2001:db8:1:2:bbbb::9")
    refute client_ip("2001:db8:1:2::1") == client_ip("2001:db8:1:3::1")
  end

  test "counts IPv4 addresses written as IPv6 by their IPv4 address" do
    assert client_ip("::ffff:203.0.113.1") == client_ip("203.0.113.1")
    refute client_ip("::ffff:203.0.113.1") == client_ip("::ffff:203.0.113.2")

    mapped = %{conn(:post, "/login") | remote_ip: {0, 0, 0, 0, 0, 0xFFFF, 0xCB00, 0x7101}}
    assert RateLimit.client_ip(mapped) == {203, 0, 113, 1}
  end

  test "counts IPv4 clients by address" do
    refute client_ip("203.0.113.1") == client_ip("203.0.113.2")
  end

  test "counts a Fly header that isn't an address by its text" do
    assert client_ip("not an address") == "not an address"
  end

  test "falls back to the connection's address without the Fly header" do
    assert RateLimit.client_ip(conn(:post, "/login")) == {127, 0, 0, 1}
  end
end
