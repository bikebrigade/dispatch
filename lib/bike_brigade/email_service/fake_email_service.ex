defmodule BikeBrigade.EmailService.FakeEmailService do
  use GenServer

  require Logger

  alias BikeBrigade.EmailService

  @behaviour EmailService

  def start_link(_opts \\ []) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  @impl GenServer
  def init(emails_sent) do
    {:ok, emails_sent}
  end

  @impl EmailService
  def send_email(email) do
    GenServer.call(__MODULE__, {:send_email, email})
  end

  def last_message() do
    GenServer.call(__MODULE__, :last_message)
  end

  @impl GenServer
  def handle_call({:send_email, email}, _from, emails_sent) do
    Logger.info("Email Not Sent. FakeEmailService#send_email(#{inspect(email)})")

    {:reply, :ok, [email | emails_sent]}
  end

  def handle_call(:last_message, _from, []), do: {:reply, nil, []}
  def handle_call(:last_message, _from, [last | _] = emails_sent), do: {:reply, last, emails_sent}
end
