defmodule BikeBrigadeWeb.MagicLinkHTML do
  use BikeBrigadeWeb, :html

  embed_templates "magic_link_html/*"

  attr :flash, :map, required: true
  slot :inner_block, required: true

  def login_card(assigns) do
    ~H"""
    <.flash kind={:info} title="Success!" flash={@flash} />
    <.flash kind={:error} title="Error!" flash={@flash} />

    <div class="flex flex-col justify-center min-h-screen-safe px-4 py-12 bg-base-200">
      <div class="w-full max-w-md mx-auto">
        <img
          class="w-auto mx-auto h-28"
          src={~p"/images/bike-brigade-black.svg"}
          alt="Toronto Bike Brigade"
        />
        <h2 class="mt-6 text-3xl font-extrabold text-center text-base-content">
          Sign in with email
        </h2>
        <div class="mt-8 card bg-base-100 shadow-sm">
          <div class="card-body">
            {render_slot(@inner_block)}
          </div>
        </div>
      </div>
    </div>
    """
  end
end
