defmodule BikeBrigadeWeb.DeliveryHelpers do
  alias BikeBrigade.Delivery.{Campaign, Task}

  alias BikeBrigade.GoogleMaps

  import BikeBrigade.Riders.Helpers, only: [first_name: 1]

  alias BikeBrigadeWeb.CampaignHelpers

  defdelegate campaign_name(campaign), to: CampaignHelpers, as: :name

  def sms_url(_campaign, _rider, %Task{dropoff_phone: nil}), do: nil
  def sms_url(_campaign, _rider, %Task{dropoff_phone: ""}), do: nil

  def sms_url(campaign, rider, task) do
    # Encode reserved characters too, so an "&" or "#" in the message can't cut the body short.
    body = URI.encode(sms_message(campaign, rider), &URI.char_unreserved?/1)
    {:sms, "#{task.dropoff_phone}?&body=#{body}"}
  end

  @doc "The text a rider sends a recipient when they arrive with a delivery."
  def sms_message(campaign, rider) do
    name = campaign_name(campaign)

    "Hi! I'm #{first_name(rider)} 🚴. I have your #{text_item(campaign)} from #{name}. Are you home?"
  end

  defp text_item(%Campaign{program: %{recipient_text_item: item}})
       when is_binary(item) and item != "",
       do: item

  defp text_item(_campaign), do: "food"

  def tel_url(%Task{dropoff_phone: nil}), do: nil
  def tel_url(%Task{dropoff_phone: ""}), do: nil

  def tel_url(%Task{dropoff_phone: dropoff_phone}) do
    {:tel, "#{dropoff_phone}"}
  end

  def embed_directions_url(assigns) do
    %{campaign: campaign, rider: rider} = assigns

    dropoff_locations = Enum.map(rider.assigned_tasks, & &1.dropoff_location)

    GoogleMaps.embed_directions_url(campaign.location, dropoff_locations)
  end

  def directions_url(assigns) do
    %{campaign: campaign, rider: rider} = assigns

    dropoff_locations = Enum.map(rider.assigned_tasks, & &1.dropoff_location)

    GoogleMaps.directions_url(campaign.location, dropoff_locations)
  end

  def open_map_url(%Task{dropoff_location: dropoff_location}) do
    GoogleMaps.open_map_url(dropoff_location)
  end

  def open_map_url(%Campaign{location: location}) do
    GoogleMaps.open_map_url(location)
  end
end
