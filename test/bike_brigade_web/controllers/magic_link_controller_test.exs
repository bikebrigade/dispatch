defmodule BikeBrigadeWeb.MagicLinkControllerTest do
  use BikeBrigadeWeb.ConnCase

  alias BikeBrigade.EmailService.FakeEmailService

  setup do
    %{user: fixture(:user)}
  end

  test "shows the email form", %{conn: conn} do
    conn = get(conn, ~p"/login/email")
    assert html_response(conn, 200) =~ "Email me a sign-in link"
  end

  test "the phone login page links to the email form", %{conn: conn} do
    conn = get(conn, ~p"/login")
    assert html_response(conn, 200) =~ ~p"/login/email"
  end

  test "emails a sign-in link to a known address", %{conn: conn, user: user} do
    conn = post(conn, ~p"/login/email", %{magic_link: %{email: String.upcase(user.email)}})

    assert html_response(conn, 200) =~ "we sent it a sign-in link"
    assert Keyword.fetch!(wait_for_email(user.email), :to) == user.email
  end

  test "redirects back when email param is missing", %{conn: conn} do
    conn = post(conn, ~p"/login/email", %{})
    assert redirected_to(conn) == ~p"/login/email"
  end

  test "gives the same answer for an unknown address", %{conn: conn} do
    conn = post(conn, ~p"/login/email", %{magic_link: %{email: "nobody@example.com"}})
    assert html_response(conn, 200) =~ "we sent it a sign-in link"
  end

  test "opening the link doesn't use it up", %{conn: conn, user: user} do
    token = request_token(conn, user)

    conn = get(conn, ~p"/login/email/#{token}")
    assert html_response(conn, 200) =~ "Sign in"
    assert Map.has_key?(BikeBrigade.MagicLinkMessenger.get_state(), token)
  end

  test "logs you in once, then the link stops working", %{conn: conn, user: user} do
    token = request_token(conn, user)

    conn = post(conn, ~p"/login/email/#{token}")
    assert redirected_to(conn) == ~p"/"
    assert get_session(conn, :user_id) == user.id

    conn = post(build_conn(), ~p"/login/email/#{token}")
    assert redirected_to(conn) == ~p"/login/email"
    refute get_session(conn, :user_id)

    conn = get(recycle(conn), ~p"/login/email")
    assert html_response(conn, 200) =~ "That sign-in link is invalid or has expired."
  end

  describe "rate limits" do
    test "refuses a sixth request for one address, known or not", %{conn: conn, user: user} do
      for email <- [user.email, "rate-limited-nobody@example.com"] do
        conn = put_req_header(conn, "fly-client-ip", "203.0.113.1")

        for _ <- 1..5 do
          conn = post(conn, ~p"/login/email", %{magic_link: %{email: email}})
          assert html_response(conn, 200) =~ "we sent it a sign-in link"
        end

        conn = post(conn, ~p"/login/email", %{magic_link: %{email: String.upcase(email)}})
        assert redirected_to(conn) == ~p"/login/email"
        assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Too many attempts"
      end
    end

    test "refuses a client after twenty requests", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.2")

      for n <- 1..20 do
        conn = post(conn, ~p"/login/email", %{magic_link: %{email: "rider#{n}@example.com"}})
        assert html_response(conn, 200) =~ "we sent it a sign-in link"
      end

      conn = post(conn, ~p"/login/email", %{magic_link: %{email: "rider21@example.com"}})
      assert redirected_to(conn) == ~p"/login/email"
    end
  end

  defp request_token(conn, user) do
    post(conn, ~p"/login/email", %{magic_link: %{email: user.email}})

    [_, token] =
      Regex.run(~r{/login/email/([\w-]+)}, Keyword.fetch!(wait_for_email(user.email), :text_body))

    token
  end

  # The email is sent from a task, so it may arrive after the request returns.
  # Fixture emails are unique, so matching the recipient ignores other tests' emails.
  defp wait_for_email(address, attempts \\ 50) do
    case FakeEmailService.last_message_to(address) do
      nil when attempts > 0 ->
        Process.sleep(10)
        wait_for_email(address, attempts - 1)

      nil ->
        flunk("no email was sent to #{address}")

      email ->
        email
    end
  end
end
