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

  @doc "The most recent email sent to `address`, or nil"
  def last_message_to(address) do
    GenServer.call(__MODULE__, {:last_message_to, address})
  end

  @impl GenServer
  def handle_call({:send_email, email}, _from, emails_sent) do
    Logger.info("Email Not Sent. FakeEmailService#send_email(#{inspect(email)})")

    {:reply, :ok, [email | emails_sent]}
  end

  def handle_call({:last_message_to, address}, _from, emails_sent) do
    {:reply, Enum.find(emails_sent, &(Keyword.fetch!(&1, :to) == address)), emails_sent}
  end
end
