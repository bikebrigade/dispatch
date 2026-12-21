defmodule BikeBrigadeWeb.EmailSignInTest do
  use BikeBrigadeWeb.ConnCase

  alias BikeBrigade.EmailService.FakeEmailService

  setup do
    %{user: fixture(:user)}
  end

  test "the sign-in page has the phone form selected and the email form alongside", %{conn: conn} do
    html = conn |> get(~p"/login") |> html_response(200)

    assert checked_method(html) == "sign-in-with-phone"
    assert html =~ "Get Login Code"
    assert html =~ "Email me a sign-in link"
  end

  test "?via=email selects the email form", %{conn: conn} do
    html = conn |> get(~p"/login?via=email") |> html_response(200)
    assert checked_method(html) == "sign-in-with-email"
  end

  test "emails a sign-in link to a known address", %{conn: conn, user: user} do
    conn = post(conn, ~p"/login", %{login: %{type: :email, email: String.upcase(user.email)}})

    assert redirected_to(conn) == ~p"/login?sent=email"
    assert Keyword.fetch!(wait_for_email(user.email), :to) == user.email
  end

  test "the page it redirects to says a link was sent if the account exists", %{conn: conn} do
    conn = get(conn, ~p"/login?sent=email")
    assert html_response(conn, 200) =~ "If an account uses that email, we sent it a sign-in link."
  end

  test "an email with a NUL byte gets the same answer as an unknown one", %{conn: conn} do
    conn = post(conn, ~p"/login", %{login: %{type: :email, email: "a\0@example.com"}})
    assert redirected_to(conn) == ~p"/login?sent=email"
  end

  test "a stale email form returns to the email tab", %{conn: conn} do
    conn =
      conn
      |> put_private(:plug_skip_csrf_protection, false)
      |> post(~p"/login", %{
        _csrf_token: "stale",
        login: %{type: :email, email: "a@example.com"}
      })

    assert redirected_to(conn, 303) == ~p"/login?via=email"
  end

  test "an email request without an email is a bad request", %{conn: conn} do
    conn = post(conn, ~p"/login", %{login: %{type: :email}})
    assert html_response(conn, 400) =~ "Sign in to your Bike Brigade account"
  end

  test "the email form posts to /login with its type", %{conn: conn} do
    form =
      conn
      |> get(~p"/login")
      |> html_response(200)
      |> Floki.parse_document!()
      |> Floki.find("#magic-link-form")

    assert Floki.attribute(form, "action") == ["/login"]
    assert Floki.attribute(form, "input[name='login[type]']", "value") == ["email"]
    assert Floki.attribute(form, "input[type=email]", "name") == ["login[email]"]
  end

  test "gives the same answer for an unknown address", %{conn: conn} do
    conn = post(conn, ~p"/login", %{login: %{type: :email, email: "nobody@example.com"}})
    assert redirected_to(conn) == ~p"/login?sent=email"
  end

  test "opening the link doesn't use it up", %{conn: conn, user: user} do
    token = request_token(conn, user)

    conn = get(conn, ~p"/login?#{%{token: token}}")
    assert html_response(conn, 200) =~ "Sign in"
    assert Map.has_key?(BikeBrigade.MagicLinkMessenger.get_state(), token)
  end

  test "logs you in once, then the link stops working", %{conn: conn, user: user} do
    token = request_token(conn, user)

    conn = post(conn, ~p"/login", %{login: %{type: :email_link, token: token}})
    assert redirected_to(conn) == ~p"/"
    assert get_session(conn, :user_id) == user.id

    conn = post(build_conn(), ~p"/login", %{login: %{type: :email_link, token: token}})
    assert redirected_to(conn) == ~p"/login?via=email"
    refute get_session(conn, :user_id)

    conn = get(recycle(conn), ~p"/login?via=email")

    assert error_alert(html_response(conn, 200)) ==
             "That sign-in link is invalid or has expired. Please try again."
  end

  test "a link stops working once the account's email changes", %{conn: conn, user: user} do
    token = request_token(conn, user)
    {:ok, _user} = BikeBrigade.Accounts.update_user(user, %{email: "new-#{user.email}"})

    conn = post(build_conn(), ~p"/login", %{login: %{type: :email_link, token: token}})
    assert redirected_to(conn) == ~p"/login?via=email"
    refute get_session(conn, :user_id)
  end

  defp error_alert(html) do
    html
    |> Floki.parse_document!()
    |> Floki.find("#sign-in-error")
    |> Floki.text()
    |> String.trim()
  end

  defp checked_method(html) do
    html
    |> Floki.parse_document!()
    |> Floki.find("input[name=sign_in_with][checked]")
    |> Floki.attribute("id")
    |> hd()
  end

  defp request_token(conn, user) do
    post(conn, ~p"/login", %{login: %{type: :email, email: user.email}})

    [_, token] =
      Regex.run(
        ~r{/login\?token=([\w-]+)},
        Keyword.fetch!(wait_for_email(user.email), :text_body)
      )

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

  describe "rate limits" do
    test "refuses a sixth request for one address, known or not", %{conn: conn, user: user} do
      for email <- [user.email, "rate-limited-nobody@example.com"] do
        conn = put_req_header(conn, "fly-client-ip", "203.0.113.1")

        for _ <- 1..5 do
          conn = post(conn, ~p"/login", %{login: %{type: :email, email: email}})
          assert redirected_to(conn) == ~p"/login?sent=email"
        end

        conn = post(conn, ~p"/login", %{login: %{type: :email, email: String.upcase(email)}})
        html = html_response(conn, 429)

        assert error_alert(html) == "Too many attempts. Please try again in 3 minutes."
        assert checked_method(html) == "sign-in-with-email"
        assert email_value(html) == String.upcase(email)
      end
    end

    test "refuses a client after twenty requests", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.2")

      for n <- 1..20 do
        conn = post(conn, ~p"/login", %{login: %{type: :email, email: "rider#{n}@example.com"}})
        assert redirected_to(conn) == ~p"/login?sent=email"
      end

      conn = post(conn, ~p"/login", %{login: %{type: :email, email: "rider21@example.com"}})

      assert error_alert(html_response(conn, 429)) ==
               "Too many attempts. Please try again in 45 seconds."
    end
  end

  defp email_value(html) do
    html
    |> Floki.parse_document!()
    |> Floki.attribute("#magic-link-form input[type=email]", "value")
    |> hd()
  end
end
