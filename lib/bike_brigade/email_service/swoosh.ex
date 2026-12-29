defmodule BikeBrigade.EmailService.Swoosh do
  import Swoosh.Email

  alias BikeBrigade.EmailService
  alias BikeBrigade.Utils

  @behaviour EmailService

  defmodule Mailer do
    use Swoosh.Mailer, otp_app: :bike_brigade
  end

  @impl EmailService
  def send_email(email) do
    new()
    |> from(Utils.fetch_env!(:email_service, :from))
    |> to(Keyword.fetch!(email, :to))
    |> subject(Keyword.fetch!(email, :subject))
    |> text_body(Keyword.fetch!(email, :text_body))
    |> Mailer.deliver()
    |> case do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, inspect(reason)}
    end
  end
end
