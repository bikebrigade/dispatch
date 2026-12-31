defmodule BikeBrigadeWeb.DeliveryHelpersTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.Delivery.{Campaign, Program, Task}
  alias BikeBrigade.Riders.Rider
  alias BikeBrigadeWeb.DeliveryHelpers

  @rider %Rider{name: "Cyndi Lauper"}

  defp campaign(program_name, text_item \\ nil),
    do: %Campaign{program: %Program{name: program_name, recipient_text_item: text_item}}

  describe "sms_message/2" do
    test "says the rider has the recipient's food" do
      assert DeliveryHelpers.sms_message(campaign("Community Fridge"), @rider) ==
               "Hi! I'm Cyndi 🚴. I have your food from Community Fridge. Are you home?"
    end

    test "uses what the program says riders are delivering" do
      assert DeliveryHelpers.sms_message(campaign("Through Ruff Times", "pet food"), @rider) ==
               "Hi! I'm Cyndi 🚴. I have your pet food from Through Ruff Times. Are you home?"
    end
  end

  test "says food when the program's item is blank" do
    assert DeliveryHelpers.sms_message(campaign("Community Fridge", ""), @rider) ==
             "Hi! I'm Cyndi 🚴. I have your food from Community Fridge. Are you home?"
  end

  describe "sms_url/3" do
    test "puts the message in the body of an sms link" do
      task = %Task{dropoff_phone: "+16475551234", dropoff_name: "Pat"}

      assert {:sms, "+16475551234?&body=" <> body} =
               DeliveryHelpers.sms_url(campaign("Community Fridge"), @rider, task)

      assert URI.decode(body) =~ "I have your food from Community Fridge"
    end

    test "keeps reserved characters inside the body" do
      task = %Task{dropoff_phone: "+16475551234", dropoff_name: "Pat"}

      {:sms, url} =
        DeliveryHelpers.sms_url(campaign("Fridge #4", "food & supplies"), @rider, task)

      [_phone, query] = String.split(url, "?", parts: 2)

      assert URI.decode_query(query)["body"] ==
               "Hi! I'm Cyndi 🚴. I have your food & supplies from Fridge #4. Are you home?"
    end
  end
end
