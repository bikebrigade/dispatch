defmodule BikeBrigadeWeb.CampaignSignupLive.MapIndex do
  @moduledoc """
  The delivery sign-up page with a map: the week as one scrolling list of days, each a
  time-scaled timeline, with a day strip and a map of pickup spots kept in view. Behind
  the `signup_map` user flag; `CampaignSignupLive.Index` is the classic page.
  """
  use BikeBrigadeWeb, :live_view

  on_mount {BikeBrigadeWeb.LiveHooks.FeatureFlags, {:require, :signup_map, "/campaigns/signup"}}

  alias BikeBrigade.Utils
  alias BikeBrigade.LocalizedDateTime
  alias BikeBrigade.Accounts
  alias BikeBrigade.Delivery
  alias BikeBrigade.Delivery.Campaign
  alias BikeBrigade.Locations
  alias BikeBrigadeWeb.CampaignSignupLive.Week

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Delivery.subscribe()
    end

    {:ok,
     socket
     |> assign(:page, :campaigns_signup)
     |> assign(:page_title, "Delivery Sign Up")
     |> assign(:current_week, Date.beginning_of_week(LocalizedDateTime.today()))}
  end

  # Data is loaded here rather than in mount, so it happens once per page load or week change.
  @impl true
  def handle_params(%{"campaign_ids" => campaign_ids}, _url, socket) do
    {:noreply,
     socket
     |> assign(:showing_urgent_campaigns, true)
     |> load({:campaign_ids, campaign_ids})}
  end

  def handle_params(params, _url, socket) do
    week =
      case params do
        %{"current_week" => week} -> Date.from_iso8601!(week)
        _ -> socket.assigns.current_week
      end

    {:noreply,
     socket
     |> assign(:showing_urgent_campaigns, false)
     |> assign(:current_week, week)
     |> load({:current_week, week})}
  end

  # -- Delivery callbacks

  @broadcasted_infos [
    :task_created,
    :task_deleted,
    :task_updated,
    :campaign_rider_created,
    :campaign_rider_updated,
    :campaign_rider_deleted
  ]

  @impl Phoenix.LiveView
  def handle_info({event, entity}, socket) when event in @broadcasted_infos do
    if entity_in_campaigns?(socket, entity.campaign_id) do
      {:noreply, refresh_campaign(socket, entity.campaign_id)}
    else
      {:noreply, socket}
    end
  end

  # A campaign was edited (e.g. rescheduled or moved): reload the list, since its day, time
  # or pickup spot may have changed. This includes campaigns not on the page, which may
  # have been rescheduled into the week being shown.
  def handle_info({:campaign_updated, %Campaign{}}, socket) do
    {:noreply, load(socket, socket.assigns.campaign_filter)}
  end

  # Opportunities are only listed in the week view. One was added, edited or removed.
  def handle_info(
        {event, _opportunity},
        %{assigns: %{campaign_filter: {:current_week, _} = campaign_filter}} = socket
      )
      when event in [:opportunity_created, :opportunity_updated, :opportunity_deleted] do
    {:noreply, load(socket, campaign_filter)}
  end

  @impl Phoenix.LiveView
  @doc "silently ignore other kinds of messages"
  def handle_info(_, socket), do: {:noreply, socket}

  ## -- End Delivery callbacks

  @impl true
  def handle_event("use_classic_signup", _params, socket) do
    case Accounts.update_user_flags(socket.assigns.current_user, %{signup_map: false}) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(
           :info,
           "Switched to the classic sign-up page. You can switch back to the map any time."
         )
         |> push_navigate(to: classic_path(socket.assigns))}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Couldn't switch to the classic view")}
    end
  end

  defp classic_path(%{campaign_filter: {:campaign_ids, ids}}),
    do: ~p"/campaigns/signup?#{%{campaign_ids: ids}}"

  defp classic_path(%{current_week: week}), do: ~p"/campaigns/signup?#{%{current_week: week}}"

  # Loads the campaigns and opportunities for `campaign_filter`, and the task counts and
  # backup-rider state for just those campaigns.
  defp load(socket, campaign_filter) do
    # Campaigns and opportunities are shown as one list of things to sign up for.
    items_by_date = fetch_campaigns_and_opportunities(campaign_filter)
    campaign_ids = for {_date, items} <- items_by_date, %Campaign{id: id} <- items, do: id

    hidden_location_ids =
      for {_date, items} <- items_by_date, item <- items, Week.location_hidden?(item) do
        item.location_id
      end

    socket
    |> assign(
      campaign_filter: campaign_filter,
      campaigns_and_opportunities: items_by_date,
      hidden_areas: Locations.neighborhood_areas(hidden_location_ids),
      campaign_task_counts: Delivery.task_counts(campaign_ids),
      backup_campaign_ids: Delivery.backup_campaign_ids(rider_id(socket), campaign_ids)
    )
    |> assign_sections()
  end

  # A task or campaign rider changed on one of the campaigns shown: refetch that campaign's
  # task counts and whether the rider is a backup on it, rather than the whole page.
  defp refresh_campaign(socket, campaign_id) do
    %{campaign_task_counts: counts, backup_campaign_ids: backup_ids} = socket.assigns

    counts =
      counts
      |> Map.delete(campaign_id)
      |> Map.merge(Delivery.task_counts([campaign_id]))

    backup_ids =
      if MapSet.member?(
           Delivery.backup_campaign_ids(rider_id(socket), [campaign_id]),
           campaign_id
         ),
         do: MapSet.put(backup_ids, campaign_id),
         else: MapSet.delete(backup_ids, campaign_id)

    socket
    |> assign(campaign_task_counts: counts, backup_campaign_ids: backup_ids)
    |> assign_sections()
  end

  defp rider_id(socket), do: socket.assigns.current_user.rider_id

  # The week view shows all seven days, even empty ones; the urgent view only the days with deliveries.
  defp assign_sections(socket) do
    %{
      campaigns_and_opportunities: items_by_date,
      campaign_task_counts: counts,
      backup_campaign_ids: backup_ids,
      hidden_areas: hidden_areas
    } = socket.assigns

    dates =
      if socket.assigns.showing_urgent_campaigns do
        Enum.map(items_by_date, fn {date, _} -> date end)
      else
        Date.range(socket.assigns.current_week, Date.add(socket.assigns.current_week, 6))
        |> Enum.to_list()
      end

    sections =
      Week.sections(dates, items_by_date, counts, rider_id(socket), backup_ids, hidden_areas)

    assign(socket, :sections, sections)
  end

  # The neighbourhoods the map shades for opportunities that hide their address, by id.
  defp areas_json(hidden_areas) do
    hidden_areas
    |> Map.new(fn {_location_id, area} -> {area.id, Map.delete(area, :id)} end)
    |> Jason.encode!()
  end

  @campaign_preloads [:program, :latest_message, :scheduled_message, location: [:neighborhood]]

  defp fetch_campaigns_and_opportunities({:campaign_ids, campaign_ids}) do
    Delivery.list_campaigns(
      campaign_ids: campaign_ids,
      preload: @campaign_preloads,
      public: true
    )
    |> Enum.reverse()
    |> Utils.ordered_group_by(&LocalizedDateTime.to_date(&1.delivery_start))
  end

  defp fetch_campaigns_and_opportunities({:current_week, current_week}) do
    opportunities =
      Delivery.list_opportunities(
        start_date: current_week,
        end_date: Date.add(current_week, 6),
        published: true,
        preload: [location: [:neighborhood], program: [:items]]
      )

    campaigns =
      Delivery.list_campaigns(
        start_date: current_week,
        end_date: Date.add(current_week, 6),
        public: true,
        preload: @campaign_preloads
      )

    (opportunities ++ campaigns)
    # By the full timestamp: sorting by UTC date alone can split a local day into two groups.
    |> Enum.sort_by(& &1.delivery_start, DateTime)
    |> Utils.ordered_group_by(&LocalizedDateTime.to_date(&1.delivery_start))
  end

  # Whether a delivery event is about a campaign on the page, e.g. a dispatcher changed its
  # tasks or another rider signed up.
  defp entity_in_campaigns?(socket, entity_campaign_id) do
    socket.assigns.campaigns_and_opportunities
    |> Enum.flat_map(fn {_date, campaigns_and_opportunities} -> campaigns_and_opportunities end)
    |> Enum.any?(fn c_or_o -> match?(%Campaign{}, c_or_o) and c_or_o.id == entity_campaign_id end)
  end

  ## -- Components

  attr :section, :map, required: true

  defp day_heading(assigns) do
    ~H"""
    <div class="sticky z-10 flex items-baseline justify-between gap-2 py-3 -mx-4 px-4 border-b border-base-300 bg-base-100 top-[var(--signup-sticky-top,0px)] xl:mx-0 xl:px-0">
      <h2 class="text-base font-bold">
        {Calendar.strftime(@section.date, "%A, %b %-d")}
        <span :if={@section.today?} class="font-medium text-base-content/60">· Today</span>
      </h2>
      <%!-- Red on phones; on wide screens the red is kept for the cards themselves --%>
      <span class={[
        "text-xs font-semibold xl:text-base-content/60",
        if(@section.open_count > 0, do: "text-error", else: "text-base-content/60")
      ]}>
        {day_summary(@section)}
      </span>
    </div>
    """
  end

  # Nothing to say about a week that's over or has no deliveries left, or one where we can't
  # tell whether spots are open (see `Week.sections/5` on `full?`).
  defp week_summary(sections) do
    upcoming = Enum.reject(sections, &(&1.past? or &1.done? or &1.items == []))
    open = upcoming |> Enum.map(& &1.open_count) |> Enum.sum()

    cond do
      upcoming == [] -> nil
      open > 0 -> "#{open} #{Inflex.inflect("spot", open)} still open this week"
      Enum.all?(upcoming, & &1.full?) -> "Every spot is filled this week"
      true -> nil
    end
  end

  attr :section, :map, required: true
  attr :wide, :boolean, default: false

  # A day in the day strip. On phones it shows a red dot when spots are open; the wide
  # version spells out the day's open count instead.
  defp day_button(assigns) do
    ~H"""
    <button
      type="button"
      data-day-button={@section.id}
      data-label={Calendar.strftime(@section.date, "%A")}
      aria-label={"#{Calendar.strftime(@section.date, "%A %B %-d")}#{if @section.open_count > 0 and not @section.past?, do: ", #{@section.open_count} spots open"}"}
      class={[
        "group/day flex flex-col items-center justify-center rounded-field border cursor-pointer",
        "border-base-300 bg-base-100 aria-current:bg-primary aria-current:border-primary aria-current:text-primary-content",
        if(@wide, do: "min-h-13 gap-0.5", else: "min-h-14 gap-0.5"),
        @section.past? && "text-base-content/60"
      ]}
    >
      <%= if @wide do %>
        <span class="text-xs font-semibold">{Calendar.strftime(@section.date, "%a %-d")}</span>
        <span class="text-[11px] font-semibold text-base-content/60 group-aria-current/day:text-primary-content/80">
          {day_count(@section)}
        </span>
      <% else %>
        <span class="text-[11px] font-semibold uppercase">
          {Calendar.strftime(@section.date, "%a")}
        </span>
        <span class="text-base font-bold leading-none">{@section.date.day}</span>
        <span
          aria-hidden="true"
          class={[
            "size-1.5 rounded-full",
            if(@section.open_count > 0 and not @section.past?, do: "bg-error", else: "bg-transparent")
          ]}
        ></span>
      <% end %>
    </button>
    """
  end

  defp day_count(%{past?: true}), do: "Done"
  defp day_count(%{items: []}), do: "None"
  defp day_count(%{done?: true}), do: "Done"
  defp day_count(%{open_count: open}) when open > 0, do: "#{open} open"
  defp day_count(%{full?: true}), do: "Full"
  defp day_count(%{items: items}), do: deliveries(items)

  defp day_summary(%{items: []}), do: "No deliveries"
  defp day_summary(%{past?: true}), do: "Completed"
  defp day_summary(%{done?: true}), do: "Completed"

  defp day_summary(%{items: items, open_count: open}) when open > 0,
    do: "#{deliveries(items)} · #{open} open"

  defp day_summary(%{items: items, full?: true}), do: "#{deliveries(items)} · all full"
  defp day_summary(%{items: items}), do: deliveries(items)

  defp deliveries(items), do: "#{length(items)} #{Inflex.inflect("delivery", length(items))}"

  attr :section, :map, required: true

  # One day's deliveries on a time-scaled timeline (positions come from Week.sections/5).
  defp timeline(assigns) do
    ~H"""
    <p :if={@section.items == []} class="py-4 text-sm text-base-content/60">
      Nothing scheduled.
    </p>
    <div
      :if={@section.items != []}
      class="relative mt-4"
      style={"height: #{@section.layout.height}px"}
    >
      <%= for tick <- @section.layout.ticks do %>
        <span
          class="absolute left-0 text-xs font-semibold leading-4 text-base-content/70"
          style={"top: #{tick.top - 8}px"}
        >
          {tick.label}
        </span>
        <span
          aria-hidden="true"
          class="absolute right-0 border-t border-base-300 left-13"
          style={"top: #{tick.top}px"}
        ></span>
      <% end %>
      <div
        :for={slot <- @section.layout.slots}
        class="absolute right-0 flex flex-col gap-1.5 left-15"
        style={"top: #{slot.top}px"}
      >
        <.delivery_card :for={item <- slot.items} item={item} section={@section} />
      </div>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :section, :map, required: true

  # Unselected, a card shows its status chip; selecting it (done by the SignupWeek hook,
  # which sets data-selected) swaps the chip for the action button.
  defp delivery_card(assigns) do
    ~H"""
    <div
      id={@item.dom_id}
      class={[
        "group flex items-center gap-2 px-2 py-1.5 border rounded-box campaign-item",
        "bg-base-200 border-base-300 data-selected:bg-primary/10 data-selected:border-primary/40",
        @item.state == :done && "opacity-70 data-selected:opacity-100"
      ]}
      style={"height: #{Week.card_height()}px"}
      data-signup-item
      data-day={@section.id}
      data-code={@item.code}
      data-name={@item.name}
      data-lat={@item.lat}
      data-lng={@item.lng}
      data-address={@item.address}
      data-area={@item.area_id}
    >
      <button
        type="button"
        data-select
        class="flex items-center flex-1 min-w-0 gap-2 text-left cursor-pointer"
      >
        <span class="min-w-9 px-1.5 py-1 text-[11px] font-bold tracking-wide text-center rounded-field bg-secondary text-secondary-content group-data-selected:bg-primary group-data-selected:text-primary-content">
          {@item.code}
        </span>
        <span class="flex flex-col flex-1 min-w-0">
          <span class="text-sm font-semibold truncate" data-test-group="campaign-name">
            {@item.name}
          </span>
          <span class="flex min-w-0 gap-1 text-xs">
            <span class="truncate text-base-content/70">
              {@item.time}<span :if={@item.location_hidden?}> · {hidden_location(@item)}</span><span :if={
                @item.address
              }> · {@item.address}</span><span
                :if={@item.neighborhood && !@item.location_hidden?}
                class="hidden md:inline"
              > · {@item.neighborhood}</span>
            </span>
            <%!-- Tablet and wider have no chip, so the open count goes here --%>
            <span
              :if={@item.state == :open}
              class="hidden font-semibold shrink-0 md:inline text-error"
            >
              · {@item.open_count} open
            </span>
          </span>
        </span>
        <%!-- Phones show a status chip that selecting swaps for the button; tablet and wider always show the button. --%>
        <span class={[
          "badge badge-sm font-bold whitespace-nowrap group-data-selected:hidden md:hidden",
          chip_class(@item.state)
        ]}>
          {@item.chip}
        </span>
      </button>
      <.card_action item={@item} />
    </div>
    """
  end

  defp hidden_location(%{neighborhood: nil}), do: "Location shared at sign-up"
  defp hidden_location(%{neighborhood: name}), do: "#{name} · address at sign-up"

  defp chip_class(:open), do: "badge-error badge-soft"
  defp chip_class(:signed_up), do: "badge-success badge-soft"
  defp chip_class(:backup), do: "badge-success badge-soft"
  defp chip_class(:external), do: "badge-primary badge-soft"
  defp chip_class(_), do: "badge-ghost text-base-content/70"

  attr :item, :map, required: true

  defp card_action(%{item: %{href: nil}} = assigns) do
    ~H"""
    <span class="hidden btn btn-sm btn-disabled group-data-selected:inline-flex md:inline-flex">
      {@item.button}
    </span>
    """
  end

  defp card_action(%{item: %{external?: true}} = assigns) do
    ~H"""
    <a
      href={@item.href}
      target="_blank"
      rel="noopener noreferrer"
      class="hidden btn btn-sm btn-primary group-data-selected:inline-flex md:inline-flex"
    >
      {@item.button}
    </a>
    """
  end

  defp card_action(assigns) do
    ~H"""
    <.link
      navigate={@item.href}
      aria-label={@item[:aria]}
      class={[
        "hidden btn btn-sm group-data-selected:inline-flex md:inline-flex",
        action_class(@item.state)
      ]}
    >
      {@item.button}
    </.link>
    """
  end

  defp action_class(:open), do: "btn-primary"
  defp action_class(:full), do: "btn-primary btn-outline"
  defp action_class(:signed_up), do: "btn-success btn-soft"
  defp action_class(:backup), do: "btn-success btn-soft"
  defp action_class(_), do: "btn-primary"
end
