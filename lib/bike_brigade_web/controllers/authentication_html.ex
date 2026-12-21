defmodule BikeBrigadeWeb.AuthenticationHTML do
  use BikeBrigadeWeb, :html

  embed_templates "authentication_html/*"

  attr :flash, :map, required: true
  attr :error, :string, default: nil
  slot :inner_block, required: true

  # Errors show in the card rather than as a toast, which dismisses itself
  # before a rider who looked away has read it
  def sign_in_card(assigns) do
    assigns = assign(assigns, :error, assigns.error || Phoenix.Flash.get(assigns.flash, :error))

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
end
