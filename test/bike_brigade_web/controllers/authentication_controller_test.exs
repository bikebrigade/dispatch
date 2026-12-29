defmodule BikeBrigadeWeb.AuthenticationControllerTest do
  use BikeBrigadeWeb.ConnCase
  alias BikeBrigade.Accounts
  alias BikeBrigade.AuthenticationMessenger

  describe "login" do
    setup do
      rider = fixture(:rider)
      {:ok, user} = Accounts.create_user_for_rider(rider)

      %{user: user}
    end

    test "shows the login page", %{conn: conn} do
      conn = get(conn, ~p"/login")
      assert html_response(conn, 200) =~ "Sign in to your Bike Brigade account"
    end

    test "errors when you send an invalid  number", %{conn: conn} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: "5555555555555555"}})
      assert html_response(conn, 200) =~ "phone number is not valid for Canada"
    end

    test "errors when you send a number that doesn't exist", %{conn: conn} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475555555"}})

      assert html_response(conn, 200) =~
               "We can&#39;t find your number. Have you signed up for Bike Brigade?"
    end

    test "shows the token page when you give a valid number", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      assert html_response(conn, 200) =~ "We sent an authentication code to your phone number"
    end

    test "errors when you send an invalid token", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})

      token = code_for(conn)
      conn = post(conn, ~p"/login", %{login: %{type: :phone, token_attempt: "not a token"}})

      html = html_response(conn, 200)
      assert html =~ "Access code is invalid. Please try again."
      assert html =~ "We sent an authentication code to your phone number"
      assert html =~ user.phone

      # Token is not regenerated after error
      assert code_for(conn) == token
    end

    test "a phone number in the query string doesn't say whether it has an account", %{
      conn: conn,
      user: user
    } do
      known =
        conn
        |> get(~p"/login?#{%{login: %{type: :phone, phone: user.phone}}}")
        |> html_response(200)

      unknown =
        build_conn()
        |> get(~p"/login?#{%{login: %{type: :phone, phone: "6475550142"}}}")
        |> html_response(200)

      refute known =~ "We sent an authentication code"
      refute unknown =~ "find your number"
      assert strip_tokens(known) == strip_tokens(unknown)
    end

    test "login params of the wrong shape are a bad request, not a crash", %{conn: conn} do
      for login <- [
            %{type: :phone, phone: %{"a" => "b"}},
            %{type: :phone, phone: ["x"]},
            %{type: :email, email: ["x"]},
            %{type: :email_link, token: %{"a" => "b"}},
            "foo",
            ["x"]
          ] do
        conn = post(conn, ~p"/login", %{login: login})
        assert html_response(conn, 400) =~ "Sign in to your Bike Brigade account"
      end
    end

    test "a missing or unknown sign-in type is a bad request", %{conn: conn, user: user} do
      for login <- [%{phone: user.phone}, %{type: "fax", phone: user.phone}] do
        conn = post(conn, ~p"/login", %{login: login})
        assert html_response(conn, 400) =~ "Sign in to your Bike Brigade account"
      end

      refute AuthenticationMessenger.get_state()
             |> Map.values()
             |> Enum.any?(&(&1.phone == user.phone))
    end

    test "the phone and code forms post their type", %{conn: conn, user: user} do
      sign_in = conn |> get(~p"/login") |> html_response(200) |> Floki.parse_document!()

      assert Floki.attribute(sign_in, "#login-form input[name='login[type]']", "value") == [
               "phone"
             ]

      code_form =
        conn
        |> post(~p"/login", %{login: %{type: :phone, phone: user.phone}})
        |> html_response(200)
        |> Floki.parse_document!()

      assert Floki.attribute(code_form, "#login-form2 input[name='login[type]']", "value") == [
               "phone"
             ]
    end

    test "a user removed before entering their code is sent back to sign in", %{
      conn: conn,
      user: user
    } do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      token = code_for(conn)
      BikeBrigade.Repo.delete!(user)

      conn = post(conn, ~p"/login", %{login: %{type: :phone, token_attempt: token}})

      assert redirected_to(conn) == ~p"/login"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Please try again"
      refute get_session(conn, :user_id)
    end

    test "cancelling from a stale code form returns to a fresh login page", %{
      conn: conn,
      user: user
    } do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      stale_csrf_token = csrf_token(conn)

      conn =
        build_conn()
        |> enable_csrf_protection()
        |> delete(~p"/login", %{_csrf_token: stale_csrf_token})

      assert redirected_to(conn, 303) == ~p"/login"
    end

    test "logs you in with valid token", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      token = code_for(conn)

      conn =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: token}})

      assert redirected_to(conn) == ~p"/"

      conn = get(conn, ~p"/home")
      assert html_response(conn, 200) =~ "Welcome!"
    end

    test "logs in and out with CSRF protection enabled", %{conn: conn, user: user} do
      conn = conn |> enable_csrf_protection() |> get(~p"/login")
      login_csrf_token = csrf_token(conn)

      conn =
        conn
        |> recycle()
        |> enable_csrf_protection()
        |> post(~p"/login", %{
          _csrf_token: login_csrf_token,
          login: %{type: :phone, phone: user.phone}
        })

      token = code_for(conn)
      token_csrf = csrf_token(conn)

      conn =
        conn
        |> recycle()
        |> enable_csrf_protection()
        |> post(~p"/login", %{
          _csrf_token: token_csrf,
          login: %{type: :phone, phone: user.phone, token_attempt: token}
        })

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :user_id) == user.id

      conn = conn |> recycle() |> enable_csrf_protection() |> get(~p"/home")
      logout_csrf_token = csrf_token(conn)
      assert logout_csrf_token != login_csrf_token

      conn =
        conn
        |> recycle()
        |> enable_csrf_protection()
        |> delete(~p"/logout", %{_csrf_token: logout_csrf_token})

      assert redirected_to(conn) == ~p"/login"
      refute get_session(conn, :user_id)
    end

    test "a stale login form returns to a fresh login page without consuming the code", %{
      conn: conn,
      user: user
    } do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      stale_csrf_token = csrf_token(conn)
      login_id = get_session(conn, :login_id)
      token = code_for(conn)

      # The form can outlive its session cookie (expiry or a login/logout in another tab).
      conn =
        build_conn()
        |> enable_csrf_protection()
        |> post(~p"/login", %{
          _csrf_token: stale_csrf_token,
          login: %{type: :phone, phone: user.phone, token_attempt: token}
        })

      assert redirected_to(conn, 303) == ~p"/login"
      refute get_session(conn, :user_id)
      assert to_string(Map.fetch!(AuthenticationMessenger.get_state(), login_id).code) == token

      conn = conn |> recycle() |> enable_csrf_protection() |> get(~p"/login")
      assert html_response(conn, 200) =~ "Your login page expired. Please try again."
      assert csrf_token(conn) != stale_csrf_token
    end

    test "other forms still reject invalid CSRF tokens", %{conn: conn, user: user} do
      conn = conn |> login_user(user) |> enable_csrf_protection()

      assert_error_sent 403, fn ->
        delete(conn, ~p"/logout", %{_csrf_token: "invalid"})
      end
    end

    test "a stale login submission preserves a session authenticated in another tab", %{
      conn: conn,
      user: user
    } do
      conn =
        conn
        |> login_user(user)
        |> enable_csrf_protection()
        |> post(~p"/login", %{
          _csrf_token: "stale-token",
          login: %{type: :phone, phone: user.phone, token_attempt: "000000"}
        })

      assert redirected_to(conn, 303) == ~p"/login"
      assert get_session(conn, :user_id) == user.id

      conn = conn |> recycle() |> enable_csrf_protection() |> get(~p"/login")
      assert redirected_to(conn) == ~p"/"
    end

    test "lets you cancel a login", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      login_id = get_session(conn, :login_id)

      conn = delete(conn, ~p"/login")
      assert redirected_to(conn) == ~p"/login"
      refute Map.has_key?(AuthenticationMessenger.get_state(), login_id)
    end

    test "a code works once", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      login_id = get_session(conn, :login_id)

      conn =
        post(conn, ~p"/login", %{
          login: %{type: :phone, phone: user.phone, token_attempt: code_for(conn)}
        })

      assert redirected_to(conn) == ~p"/"
      refute Map.has_key?(AuthenticationMessenger.get_state(), login_id)
    end

    test "only the session that asked for a code can use it", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      code = code_for(conn)

      other =
        build_conn()
        |> post(~p"/login", %{
          login: %{type: :phone, phone: user.phone, token_attempt: to_string(code)}
        })

      assert redirected_to(other) == ~p"/login"
      refute get_session(other, :user_id)

      conn =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: code}})

      assert get_session(conn, :user_id) == user.id
    end

    test "a huge code is refused without touching the code messenger", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      code = code_for(conn)
      messenger = GenServer.whereis(AuthenticationMessenger.name())

      huge = String.duplicate("1", 2_000_000)

      result =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: huge}})

      assert html_response(result, 200) =~ "Access code is invalid. Please try again."
      assert GenServer.whereis(AuthenticationMessenger.name()) == messenger

      # Refused before reaching the messenger, so it doesn't use up a guess
      assert %{wrong_attempts: 0} =
               Map.fetch!(AuthenticationMessenger.get_state(), get_session(conn, :login_id))

      conn =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: code}})

      assert get_session(conn, :user_id) == user.id
    end

    test "five wrong codes use up the code", %{conn: conn, user: user} do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      code = code_for(conn)

      for _ <- 1..5 do
        post(conn, ~p"/login", %{
          login: %{type: :phone, phone: user.phone, token_attempt: "000000"}
        })
      end

      conn =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: code}})

      assert redirected_to(conn) == ~p"/login"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "expired"
    end

    test "someone else asking for codes doesn't stop a rider signing in", %{
      conn: conn,
      user: user
    } do
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone}})
      code = code_for(conn)

      for n <- 1..6 do
        build_conn()
        |> put_req_header("fly-client-ip", "203.0.113.#{20 + n}")
        |> post(~p"/login", %{login: %{type: :phone, phone: user.phone}})
      end

      conn =
        post(conn, ~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: code}})

      assert get_session(conn, :user_id) == user.id
    end
  end

  defp code_for(conn) do
    Map.fetch!(AuthenticationMessenger.get_state(), get_session(conn, :login_id)).code
    |> to_string()
  end

  defp enable_csrf_protection(conn) do
    put_private(conn, :plug_skip_csrf_protection, false)
  end

  defp csrf_token(conn) do
    conn
    |> html_response(200)
    |> Floki.parse_document!()
    |> Floki.find("meta[name=csrf-token]")
    |> Floki.attribute("content")
    |> hd()
  end

  # Pages differ only by their CSRF tokens
  defp strip_tokens(html),
    do: Regex.replace(~r/(csrf-token" content=|_csrf_token"[^>]*value=)"[^"]*"/, html, "\1")

  describe "login rate limits" do
    test "email sign-in doesn't use up the texting limits", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.50")

      for n <- 1..30 do
        post(conn, ~p"/login", %{login: %{type: :email_link, token: "not-a-token-#{n}"}})
      end

      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475550142"}})
      assert html_response(conn, 200) =~ "We can&#39;t find your number"
    end

    test "makes a phone number wait after three codes, from any address, however it's written",
         %{conn: conn} do
      for n <- 1..3 do
        conn =
          conn
          |> put_req_header("fly-client-ip", "203.0.113.#{n}")
          |> post(~p"/login", %{login: %{type: :phone, phone: "6475550100"}})

        assert html_response(conn, 200) =~ "We can&#39;t find your number"
      end

      conn =
        conn
        |> put_req_header("fly-client-ip", "203.0.113.4")
        |> post(~p"/login", %{login: %{type: :phone, phone: "(647) 555-0100"}})

      html = html_response(conn, 429)
      assert error_alert(html) == "Too many attempts. Please try again in 2 seconds."
      assert phone_value(html) == "+16475550100"
    end

    test "checking codes doesn't count toward the phone backoff", %{conn: conn} do
      for _ <- 1..5 do
        conn =
          post(conn, ~p"/login", %{
            login: %{type: :phone, phone: "6475550100", token_attempt: "000000"}
          })

        assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "expired"
      end
    end

    test "an address that used up its texting budget can still check its code", %{conn: conn} do
      {:ok, user} = Accounts.create_user_for_rider(fixture(:rider))

      conn =
        conn
        |> put_req_header("fly-client-ip", "203.0.113.40")
        |> post(~p"/login", %{login: %{type: :phone, phone: user.phone}})

      code = code_for(conn)

      for n <- 1..29 do
        build_conn()
        |> put_req_header("fly-client-ip", "203.0.113.40")
        |> post(~p"/login", %{login: %{type: :phone, phone: "not a number #{n}"}})
      end

      refused =
        build_conn()
        |> put_req_header("fly-client-ip", "203.0.113.40")
        |> post(~p"/login", %{login: %{type: :phone, phone: "not a number"}})

      assert error_alert(html_response(refused, 429)) ==
               "Too many attempts. Please try again in 30 seconds."

      conn =
        conn
        |> recycle()
        |> put_req_header("fly-client-ip", "203.0.113.40")
        |> post(~p"/login", %{login: %{type: :phone, phone: user.phone, token_attempt: code}})

      assert get_session(conn, :user_id) == user.id
    end

    test "numbers that don't parse don't share a backoff", %{conn: conn} do
      for n <- 1..5 do
        conn =
          conn
          |> put_req_header("fly-client-ip", "203.0.113.#{30 + n}")
          |> post(~p"/login", %{login: %{type: :phone, phone: "not a number"}})

        assert html_response(conn, 200) =~ "not a number"
      end
    end

    test "a refused request says to wait until every limit would let it through", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.12")

      # The backoff refuses requests 4 to 9, but each still counts toward the ten-code limit
      for _ <- 1..9 do
        post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475550100"}})
      end

      # The backoff refuses the tenth too; the ten-code limit is what makes the next one wait
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475550100"}})
      assert error_alert(html_response(conn, 429)) =~ ~r/try again in \d+ minutes/
    end

    test "padded or capitalised, one email shares one limit", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.13")

      for email <-
            ["rider@example.com", " RIDER@example.com ", "Rider@Example.com"] ++
              ["rider@example.com ", "rider@EXAMPLE.COM"] do
        conn = post(conn, ~p"/login", %{login: %{type: :email, email: email}})
        assert redirected_to(conn) == ~p"/login?sent=email"
      end

      conn = post(conn, ~p"/login", %{login: %{type: :email, email: "rider@example.com"}})
      assert html_response(conn, 429) =~ "Too many attempts"
    end

    test "limits one address to ten codes for one number", %{conn: conn} do
      conn = put_req_header(conn, "fly-client-ip", "203.0.113.10")

      # The backoff refuses most of these, but each still counts toward the limit
      for _ <- 1..10 do
        post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475550100"}})
      end

      # The backoff never waits more than a minute, so minutes mean this limit refused it
      conn = post(conn, ~p"/login", %{login: %{type: :phone, phone: "6475550100"}})
      assert error_alert(html_response(conn, 429)) =~ ~r/try again in \d+ minutes/

      other =
        build_conn()
        |> put_req_header("fly-client-ip", "203.0.113.11")
        |> post(~p"/login", %{login: %{type: :phone, phone: "6475550100"}})

      refute (other |> response(other.status) |> error_alert() || "") =~ "minutes"
    end
  end

  defp error_alert(html) do
    case html |> Floki.parse_document!() |> Floki.find("#sign-in-error") do
      [] -> nil
      alert -> alert |> Floki.text() |> String.trim()
    end
  end

  defp phone_value(html) do
    html
    |> Floki.parse_document!()
    |> Floki.attribute("#login-form input[type=tel]", "value")
    |> hd()
  end
end
