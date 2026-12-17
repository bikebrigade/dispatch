defmodule BikeBrigade.EmailService do
  use BikeBrigade.Adapter, :email_service

  @type error :: {:error, String.t()}

  @callback send_email(keyword()) :: :ok | error

  @doc "Sends an email (`:to`, `:subject` and `:text_body`) with the configured adapter"
  @spec send_email(keyword()) :: :ok | error
  def send_email(email) do
    unless Keyword.keyword?(email) and email != [] do
      raise ArgumentError, "expected a non-empty keyword list, got: #{inspect(email)}"
    end

    adapter().send_email(email)
  end
end
