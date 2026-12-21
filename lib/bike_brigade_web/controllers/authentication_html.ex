defmodule BikeBrigadeWeb.AuthenticationHTML do
  use BikeBrigadeWeb, :html

  embed_templates "authentication_html/*"

  attr :flash, :map, required: true
  attr :error, :string, default: nil
  attr :retry_in, :integer, default: nil, doc: "ms until a rate-limited request may try again"
  slot :inner_block, required: true

  # Errors show in the card rather than as a toast, which dismisses itself
  # before a rider who looked away has read it
  def sign_in_card(assigns) do
    assigns = assign(assigns, :error, error_text(assigns.error, assigns.retry_in, assigns.flash))

    ~H"""
    <.flash kind={:info} title="Success!" flash={@flash} />
    <.flash kind={:warn} title="Alert!" flash={@flash} />

    <div class="flex flex-col justify-center px-4 py-12 min-h-screen-safe bg-base-200">
      <div class="w-full max-w-md mx-auto">
        <img
          class="w-auto mx-auto h-28"
          src={~p"/images/bike-brigade-black.svg"}
          alt="Toronto Bike Brigade"
        />
        <h2 class="mt-6 text-3xl font-extrabold text-center lg:text-4xl text-base-content">
          Sign in to your Bike Brigade account
        </h2>
        <div class="mt-8 shadow-sm card bg-base-100">
          <div class="gap-4 card-body">
            <div :if={@error} id="sign-in-error" role="alert" class="alert alert-error alert-soft">
              <Heroicons.exclamation_circle mini class="size-5 shrink-0" />
              <span>{@error}</span>
            </div>
            {render_slot(@inner_block)}
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp error_text(nil, nil, flash), do: Phoenix.Flash.get(flash, :error)

  defp error_text(nil, wait_ms, _flash),
    do: "Too many attempts. Please try again in #{wait_text(wait_ms)}."

  defp error_text(error, _wait_ms, _flash), do: error

  @doc false
  @spec wait_text(pos_integer()) :: String.t()
  def wait_text(wait_ms) do
    case {div(wait_ms + 999, 1_000), div(wait_ms + 59_999, 60_000)} do
      {1, _} -> "a second"
      {seconds, _} when seconds < 60 -> "#{seconds} seconds"
      {_, 1} -> "a minute"
      {_, minutes} -> "#{minutes} minutes"
    end
  end
end
