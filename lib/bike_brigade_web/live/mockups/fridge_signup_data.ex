defmodule BikeBrigadeWeb.Mockups.FridgeSignupData do
  @moduledoc """
  Hardcoded fake data for the community fridge signup UI mockups.

  Dev-only. Nothing here touches the database.
  """

  @areas [
    %{id: "west", name: "West End", color: "purple"},
    %{id: "downtown", name: "Downtown", color: "blue"},
    %{id: "east", name: "East End", color: "orange"}
  ]

  @fridges [
    %{
      id: 1,
      short: "Brock",
      name: "Brock Fridge",
      address: "124 Brock Ave",
      area: "west",
      lat: 43.6442,
      lng: -79.4318,
      distance_km: 1.4,
      pair_preferred: false,
      slots: 2,
      description: "Fridge and dry pantry on the front lawn. Leave produce in the fridge."
    },
    %{
      id: 2,
      short: "Adelaide",
      name: "Adelaide Fridge",
      address: "782 Adelaide St W",
      area: "west",
      lat: 43.6440,
      lng: -79.4103,
      distance_km: 0.6,
      pair_preferred: false,
      slots: 2,
      description: "Beside the cafe patio. Use the side gate after 8pm."
    },
    %{
      id: 3,
      short: "Crawford",
      name: "Crawford (Dundas W)",
      address: "256 Crawford St",
      area: "west",
      lat: 43.6505,
      lng: -79.4195,
      distance_km: 0.5,
      pair_preferred: false,
      slots: 1,
      description: "Small fridge, fills up fast. One rider is usually enough."
    },
    %{
      id: 4,
      short: "Lowther",
      name: "Lowther Fridge",
      address: "188 Lowther Ave",
      area: "downtown",
      lat: 43.6702,
      lng: -79.4020,
      distance_km: 2.6,
      pair_preferred: false,
      slots: 2,
      description: "In the church laneway, Annex."
    },
    %{
      id: 5,
      short: "Baldwin",
      name: "Baldwin Fridge",
      address: "176 Baldwin St",
      area: "downtown",
      lat: 43.6556,
      lng: -79.4027,
      distance_km: 1.2,
      pair_preferred: false,
      slots: 2,
      description: "Kensington Market. Busy street, lock up nearby."
    },
    %{
      id: 6,
      short: "Cecil",
      name: "Cecil (Wildseed Centre)",
      address: "24 Cecil St",
      area: "downtown",
      lat: 43.6567,
      lng: -79.3955,
      distance_km: 1.7,
      pair_preferred: true,
      slots: 2,
      description: "Large fridge plus freezer. Pairs preferred for heavy loads."
    },
    %{
      id: 7,
      short: "Queen E",
      name: "Queen East Fridge",
      address: "946 Queen St E",
      area: "east",
      lat: 43.6608,
      lng: -79.3404,
      distance_km: 6.3,
      pair_preferred: false,
      slots: 1,
      description: "Leslieville. Long ride, trailers appreciated."
    },
    %{
      id: 8,
      short: "Danforth",
      name: "Danforth (Carrot Green Roof)",
      address: "320 Danforth Ave",
      area: "east",
      lat: 43.6773,
      lng: -79.3530,
      distance_km: 6.1,
      pair_preferred: true,
      slots: 2,
      description: "On the Carrot Common patio. Pairs preferred."
    },
    %{
      id: 9,
      short: "Westlake",
      name: "Westlake Fridge",
      address: "250 Westlake Ave",
      area: "east",
      lat: 43.6965,
      lng: -79.3155,
      distance_km: 9.4,
      pair_preferred: false,
      slots: 1,
      description: "Furthest fridge, East York. Long ride."
    }
  ]

  # Existing preference-style signups (mocks A & B).
  # `picks` are fridge ids or "any:<area_id>".
  @preference_signups [
    %{name: "Carmen R", picks: ["any:west"], buddy: false, notes: nil},
    %{name: "Dana K", picks: [2], buddy: false, notes: nil},
    %{name: "Mateo S", picks: [1, 4, 6, 2], buddy: false, notes: nil},
    %{name: "Priya M", picks: [4, 6], buddy: false, notes: "East End too"},
    %{name: "Marco L", picks: ["any:west"], buddy: false, notes: nil},
    %{name: "Devon T", picks: ["any:west"], buddy: false, notes: "First time from this location"},
    %{name: "Dee W", picks: [1], buddy: false, notes: nil},
    %{name: "Sanjay P", picks: [2], buddy: false, notes: nil},
    %{name: "Phoebe A", picks: [1, 6, 4, 3], buddy: false, notes: nil},
    %{name: "Jules N", picks: [], buddy: true, notes: "First delivery!"}
  ]

  # Existing claim-style signups (mock C): fridge_id => list of riders
  @claims %{
    1 => ["Dee W"],
    2 => ["Dana K", "Sanjay P"],
    3 => [],
    4 => ["Priya M"],
    5 => [],
    6 => ["Mateo S"],
    7 => [],
    8 => [],
    9 => []
  }

  @area_flex_claims %{
    "west" => ["Carmen R", "Marco L"],
    "downtown" => [],
    "east" => []
  }

  @buddies %{
    6 => ["Jules N"]
  }

  def campaign do
    %{
      program: "Trinity Bellwoods Farmers Market",
      date: "Tuesday, October 27",
      pickup_time: "7:15 PM",
      pickup_address: "Trinity Bellwoods Park, north side by Dundas/Crawford",
      pickup_lat: 43.6490,
      pickup_lng: -79.4140,
      blurb:
        "Varying amounts of farmers market donations will need to be picked up and delivered to community fridges around the city. Donations can be unpredictable, so trailers, milk crates, etc. are very helpful.",
      guide_url: "#"
    }
  end

  def areas, do: @areas
  def area(id), do: Enum.find(@areas, &(&1.id == id))
  def fridges, do: @fridges
  def fridge(id), do: Enum.find(@fridges, &(&1.id == id))
  def fridges_in(area_id), do: Enum.filter(@fridges, &(&1.area == area_id))
  def preference_signups, do: @preference_signups
  def claims, do: @claims
  def area_flex_claims, do: @area_flex_claims
  def buddies, do: @buddies

  @doc "Names of other riders who picked a given fridge id or \"any:area\" key"
  def interested(pick) do
    for %{name: name, picks: picks} <- @preference_signups, pick in picks, do: name
  end

  def pick_label("any:" <> area_id), do: "Any #{area(area_id).name} fridge"
  def pick_label(id) when is_integer(id), do: fridge(id).name

  def area_badge_class("west"), do: "bg-purple-100 text-purple-800 ring-purple-200"
  def area_badge_class("downtown"), do: "bg-blue-100 text-blue-800 ring-blue-200"
  def area_badge_class("east"), do: "bg-orange-100 text-orange-800 ring-orange-200"

  def area_marker_color("west"), do: "#7e3af2"
  def area_marker_color("downtown"), do: "#1c64f2"
  def area_marker_color("east"), do: "#ff5a1f"
end
