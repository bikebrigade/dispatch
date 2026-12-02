defmodule BikeBrigadeWeb.CampaignSignupLive.Week do
  @moduledoc """
  Turns the campaigns and opportunities shown on the delivery sign-up page into what the
  page renders: one section per day, each laid out as a time-scaled timeline of cards,
  plus the data the map needs for each card (its code and pickup coordinates).
  """

  alias BikeBrigade.LocalizedDateTime
  alias BikeBrigade.Delivery.{Campaign, Opportunity, Program}
  alias BikeBrigade.Locations.Location

  import BikeBrigadeWeb.CampaignHelpers, only: [name: 1, pickup_window: 1, campaign_in_past: 1]

  # Timeline geometry, in px. Cards have a fixed height so they can be placed by time on
  # the server; where several start together and need more room than their hour, every
  # card and hour line after them shifts down.
  @hour_px 64
  @card_px 56
  @card_gap_px 6

  def card_height, do: @card_px

  @doc """
  Builds the day sections for `dates`, in order. `items_by_date` is the page's
  `{date, [campaign_or_opportunity]}` list; dates with nothing on them get an empty section.
  `backup_campaign_ids` are the campaigns the rider is a backup rider on. `hidden_areas` is
  the neighbourhood of each opportunity that hides its address, by location id (see
  `BikeBrigade.Locations.neighborhood_areas/1`).
  """
  def sections(
        dates,
        items_by_date,
        task_counts,
        rider_id,
        backup_campaign_ids \\ MapSet.new(),
        hidden_areas \\ %{}
      ) do
    rider = %{id: rider_id, backup_campaign_ids: backup_campaign_ids}
    today = LocalizedDateTime.today()
    by_date = Map.new(items_by_date)

    for date <- dates do
      items =
        by_date
        |> Map.get(date, [])
        |> Enum.map(&item(&1, task_counts, rider, hidden_areas))
        |> Enum.sort_by(& &1.start_minutes)

      %{
        date: date,
        id: "day-#{Date.to_iso8601(date)}",
        today?: date == today,
        past?: Date.compare(date, today) == :lt,
        items: items,
        open_count: Enum.reduce(items, 0, &(&1.open_count + &2)),
        full?: full?(items),
        done?: items != [] and Enum.all?(items, &(&1.state == :done)),
        layout: layout(items)
      }
    end
  end

  # A day is full when it has deliveries still to come and we know none has an open spot.
  # An open count of zero isn't enough: opportunities sign up elsewhere and campaigns that
  # aren't ready have no deliveries yet, so neither says anything about open spots, and a
  # delivery that's over counts zero whether or not it was filled.
  defp full?(items) do
    upcoming = Enum.reject(items, &(&1.state == :done))

    upcoming != [] and
      Enum.all?(upcoming, &(&1.open_count == 0 and &1.state not in [:external, :not_ready]))
  end

  @doc "The section to open the page on: today if it's shown, otherwise the first one."
  def initial_section(sections) do
    Enum.find(sections, hd(sections), & &1.today?)
  end

  @doc "Whether this is an opportunity that hides its pickup address."
  def location_hidden?(c_or_o), do: match?(%Opportunity{hide_address: true}, c_or_o)

  defp item(c_or_o, task_counts, rider, hidden_areas) do
    # An opportunity can hide its pickup address. Its card then gives only the neighbourhood,
    # and the map shades that neighbourhood instead of showing a pin.
    location_hidden? = location_hidden?(c_or_o)
    location = if location_hidden?, do: nil, else: c_or_o.location
    area = if location_hidden?, do: hidden_areas[c_or_o.location_id]
    start = LocalizedDateTime.localize(c_or_o.delivery_start)

    %{
      dom_id: dom_id(c_or_o),
      name: name(c_or_o),
      code: code(c_or_o),
      time: pickup_window(c_or_o),
      start_minutes: start.hour * 60 + start.minute,
      location_hidden?: location_hidden?,
      address: address(location),
      neighborhood: if(area, do: area.name, else: neighborhood(location)),
      area_id: area && area.id,
      lat: BikeBrigadeWeb.LiveHelpers.lat(location),
      lng: BikeBrigadeWeb.LiveHelpers.lng(location)
    }
    |> Map.merge(state(c_or_o, task_counts, rider))
  end

  def dom_id(%Opportunity{id: id}), do: "opportunity-#{id}"
  def dom_id(%Campaign{id: id}), do: "campaign-#{id}"

  defp code(%{program: %Program{} = program}), do: Program.short_code(program)
  defp code(c_or_o), do: Program.short_code(name(c_or_o))

  defp address(%Location{address: address}) when is_binary(address), do: address
  defp address(_), do: nil

  defp neighborhood(%Location{neighborhood: %{name: name}}), do: name
  defp neighborhood(_), do: nil

  # The same states as the old sign-up button. `chip` is what an unselected card shows;
  # selecting the card swaps it for the button.
  defp state(%Opportunity{} = opportunity, _task_counts, _rider) do
    if campaign_in_past(opportunity) do
      done()
    else
      %{
        state: :external,
        chip: "External",
        button: "Sign up ↗",
        href: opportunity.signup_link,
        external?: true,
        open_count: 0
      }
    end
  end

  defp state(%Campaign{} = campaign, task_counts, %{id: rider_id} = rider) do
    counts = task_counts[campaign.id]
    href = "/campaigns/signup/#{campaign.id}/"
    open = if counts, do: counts.total_tasks - counts.filled_tasks, else: 0

    cond do
      campaign_in_past(campaign) ->
        done()

      rider_id && counts && (counts.rider_ids_counts[rider_id] || 0) > 0 ->
        count = counts.rider_ids_counts[rider_id]

        %{
          state: :signed_up,
          chip: "✓ You",
          button: "Signed up · #{count}",
          aria: "Signed up for #{count} #{Inflex.inflect("delivery", count)}",
          href: href,
          open_count: open
        }

      # A backup rider holds no delivery, so this comes from campaigns_riders, not the task counts.
      MapSet.member?(rider.backup_campaign_ids, campaign.id) ->
        %{
          state: :backup,
          chip: "✓ Backup",
          button: "Backup ✓",
          aria: "You're a backup rider",
          href: href,
          open_count: open
        }

      is_nil(counts) ->
        %{state: :not_ready, chip: "Not ready", button: "Not ready yet", href: nil, open_count: 0}

      counts.filled_tasks >= counts.total_tasks ->
        %{state: :full, chip: "Full", button: "Join as backup", href: href, open_count: 0}

      true ->
        %{state: :open, chip: "#{open} open", button: "Sign up", href: href, open_count: open}
    end
    |> Map.put_new(:external?, false)
  end

  defp done do
    %{state: :done, chip: "Done", button: "Completed", href: nil, external?: false, open_count: 0}
  end

  # Hour lines and card groups for one day, placed by start time (`@hour_px` per hour).
  defp layout([]), do: %{height: 0, ticks: [], slots: []}

  defp layout(items) do
    first_hour = items |> Enum.map(&div(&1.start_minutes, 60)) |> Enum.min()
    last_hour = items |> Enum.map(&div(&1.start_minutes, 60)) |> Enum.max()

    ticks = for h <- first_hour..(last_hour + 1), do: {:tick, h * 60, h}

    slots =
      items
      |> Enum.chunk_by(& &1.start_minutes)
      |> Enum.map(fn [first | _] = group -> {:slot, first.start_minutes, group} end)

    {placed, cursor, _shift} =
      (ticks ++ slots)
      # hour lines come before cards starting on the hour
      |> Enum.sort_by(fn {kind, t, _} -> {t, if(kind == :tick, do: 0, else: 1)} end)
      |> Enum.reduce({[], 0, 0}, fn {kind, t, data}, {acc, cursor, shift} ->
        ideal = (t - first_hour * 60) * @hour_px / 60 + shift
        y = max(ideal, cursor)
        shift = shift + (y - ideal)

        case kind do
          :tick ->
            {[{:tick, round(y), hour_label(data)} | acc], max(cursor, y), shift}

          :slot ->
            height = length(data) * (@card_px + @card_gap_px)
            {[{:slot, round(y) + 4, data} | acc], y + 4 + height + 4, shift}
        end
      end)

    placed = Enum.reverse(placed)

    %{
      height: round(cursor) + 12,
      ticks: for({:tick, top, label} <- placed, do: %{top: top, label: label}),
      slots: for({:slot, top, group} <- placed, do: %{top: top, items: group})
    }
  end

  # `hour` can be 24: the line closing a day whose last delivery starts at 11 PM.
  defp hour_label(hour) do
    hour = rem(hour, 24)
    h = rem(hour, 12)
    "#{if h == 0, do: 12, else: h} #{if hour < 12, do: "AM", else: "PM"}"
  end
end
