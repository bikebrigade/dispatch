defmodule BikeBrigadeWeb.Mockups.FridgeSignupComponents do
  @moduledoc "Shared pieces for the community fridge signup mockups (dev-only)."
  use BikeBrigadeWeb, :html

  alias BikeBrigadeWeb.Mockups.FridgeSignupData, as: Data

  @mocks [
    {"a", "A · Checklist", "Pick preferred fridges from a list, grouped by area"},
    {"b", "B · Map wizard", "Step-by-step: how you ride → pick on a map → confirm"},
    {"c", "C · Claim a spot", "Each fridge has rider spots; claim one, first come first served"},
    {"d", "D · Delivery rows", "The existing delivery signup layout, with fridge destinations"},
    {"e", "E · Simple preferences", "One compact list and a signup form"},
    {"f", "F · Area first", "Choose an area, with optional fridge preferences"}
  ]

  attr :current, :string, required: true

  def mock_nav(assigns) do
    assigns = assign(assigns, :mocks, @mocks)

    ~H"""
    <div class="p-3 mb-6 text-sm border border-dashed rounded-lg border-amber-400 bg-amber-50">
      <div class="flex flex-wrap items-center gap-2">
        <span class="font-semibold text-amber-900">UI mockup:</span>
        <.link
          :for={{key, label, _desc} <- @mocks}
          navigate={"/mockups/fridge_signup/#{key}"}
          class={[
            "px-3 py-1 rounded-full ring-1",
            if(key == @current,
              do: "bg-amber-600 text-white ring-amber-600",
              else: "bg-white text-amber-900 ring-amber-300 hover:bg-amber-100"
            )
          ]}
        >
          {label}
        </.link>
        <.link
          navigate={"/mockups/fridge_signup/#{@current}"}
          class="ml-auto text-xs underline text-amber-800"
        >
          reset
        </.link>
      </div>
      <p :for={{key, _label, desc} <- @mocks} :if={key == @current} class="mt-2 text-amber-800">
        {desc}. Fake data, nothing is saved.
      </p>
    </div>
    """
  end

  def campaign_header(assigns) do
    assigns = assign(assigns, :campaign, Data.campaign())

    ~H"""
    <div class="mb-6">
      <div class="flex items-center gap-2 text-xs font-medium tracking-wide uppercase text-emerald-700">
        <Heroicons.archive_box mini class="w-4 h-4" /> Community fridge delivery
      </div>
      <h1 class="mt-1 text-2xl font-bold text-gray-900">{@campaign.program}</h1>
      <div class="flex flex-wrap mt-2 text-sm text-gray-700 gap-x-5 gap-y-1">
        <span class="flex items-center gap-1">
          <Heroicons.calendar mini class="w-4 h-4 text-gray-400" />{@campaign.date}
        </span>
        <span class="flex items-center gap-1">
          <Heroicons.clock mini class="w-4 h-4 text-gray-400" />Pickup {@campaign.pickup_time}
        </span>
        <span class="flex items-center gap-1">
          <Heroicons.map_pin mini class="w-4 h-4 text-gray-400" />{@campaign.pickup_address}
        </span>
      </div>
      <p class="max-w-3xl mt-3 text-sm text-gray-600">{@campaign.blurb}</p>
      <a href={@campaign.guide_url} class="inline-block mt-2 text-sm link">
        Read the community fridge delivery guide →
      </a>
    </div>
    """
  end

  attr :area, :string, required: true
  attr :class, :string, default: nil

  def area_badge(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium ring-1",
      Data.area_badge_class(@area),
      @class
    ]}>
      {Data.area(@area).name}
    </span>
    """
  end

  attr :names, :list, required: true
  attr :you, :boolean, default: false
  attr :max, :integer, default: 3

  @doc "A compact 'who else picked this' line"
  def interest(assigns) do
    ~H"""
    <div class="flex items-center gap-1.5 text-xs text-gray-500">
      <Heroicons.users mini class="w-4 h-4 text-gray-400 shrink-0" />
      <%= cond do %>
        <% @names == [] and not @you -> %>
          <span class="font-medium text-emerald-700">No one yet, be the first!</span>
        <% true -> %>
          <span>
            <span :if={@you} class="font-semibold text-gray-900">You</span><span :if={
              @you and @names != []
            }>, </span>{Enum.take(@names, @max) |> Enum.join(", ")}<span :if={length(@names) > @max}> +{length(
              @names
            ) - @max}</span>
          </span>
      <% end %>
    </div>
    """
  end

  def initials(name) do
    name |> String.split() |> Enum.map_join(&String.first/1)
  end
end
