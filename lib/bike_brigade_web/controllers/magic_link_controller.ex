defmodule BikeBrigadeWeb.MagicLinkController do
  use BikeBrigadeWeb, :controller

  alias BikeBrigade.Accounts
  alias BikeBrigade.Accounts.User
  alias BikeBrigade.MagicLinkMessenger
  alias BikeBrigadeWeb.AuthenticationController

  def new(conn, _params) do
    conn
    |> render("new.html", form: email_form(), sent: false, layout: false)
  end

  def create(conn, %{"magic_link" => %{"email" => email}}) when is_binary(email) do
    if user = Accounts.get_user_by_email(email) do
      # Fire-and-forget. The messenger logs email send failures.
      _ = MagicLinkMessenger.send_link(user)
    end

    # Same page either way; timing still differs slightly for known accounts
    conn
    |> render("new.html", form: email_form(), sent: true, layout: false)
  end

  def create(conn, _params), do: redirect(conn, to: ~p"/login/email")

  # Only shows a button: email scanners that open links must not use up the token
  def show(conn, %{"token" => token}) do
    conn
    |> render("show.html", token: token, layout: false)
  end

  def login(conn, %{"token" => token}) do
    with {:ok, user_id} <- MagicLinkMessenger.consume_token(token),
         %User{} = user <- Accounts.get_user(user_id) do
      conn
      |> put_flash(:info, "Welcome!")
      |> AuthenticationController.do_login(user)
      |> redirect(to: ~p"/")
    else
      _ ->
        conn
        |> put_flash(:error, "That sign-in link is invalid or has expired. Please try again.")
        |> redirect(to: ~p"/login/email")
    end
  end

  defp email_form(), do: Phoenix.Component.to_form(%{"email" => ""}, as: :magic_link)
end
