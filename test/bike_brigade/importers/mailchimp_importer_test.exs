defmodule BikeBrigade.Tasks.MailchimpImporterTest do
  use BikeBrigade.DataCase

  alias BikeBrigade.Repo
  alias BikeBrigade.Tasks.MailchimpImporter
  alias BikeBrigade.MailchimpApi.FakeMailchimp
  alias BikeBrigade.SlackApi.FakeSlack
  alias BikeBrigade.SmsService.FakeSmsService

  alias BikeBrigade.Riders
  alias BikeBrigade.Messaging

  @list_id "LIST_ID"

  @member %{
    id: "123",
    email_address: "dispatcher@example.com",
    status: "subscribed",
    timestamp_opt: "2019-08-24T14:15:22Z",
    merge_fields: %{
      FNAME: "Morty",
      PHONEYUI_: "647-555-5555",
      PHONE: "647-555-5555",
      TEXTYUI_3: "1508 Davenport Rd"
    }
  }

  describe "parse_mailchimp_attrs/1" do
    test "is successful if fields from Mailchimp are valid" do
      {:ok, expected_fields} = MailchimpImporter.parse_mailchimp_attrs(@member)
      address = expected_fields[:location][:address]
      assert address == "1508 Davenport Rd"
    end

    test "returns an error if the phone number is not a valid Canadian number" do
      invalid_attrs = put_in(@member, [:merge_fields, :PHONEYUI_], "oops")
      assert {:error, _} = MailchimpImporter.parse_mailchimp_attrs(invalid_attrs)
    end

    test "returns an error if address fails geocoding" do
      invalid_attrs = put_in(@member, [:merge_fields, :TEXTYUI_3], "oops")

      assert {:error, {:update_location, _}} =
               MailchimpImporter.parse_mailchimp_attrs(invalid_attrs)
    end
  end

  describe "sync_riders/0" do
    setup do
      saved_env = Application.get_env(:bike_brigade, BikeBrigade.Tasks.MailchimpImporter)

      Application.put_env(
        :bike_brigade,
        BikeBrigade.Tasks.MailchimpImporter,
        Keyword.put(saved_env, :list_id, @list_id)
      )

      on_exit(fn ->
        FakeMailchimp.clear_members(@list_id)

        Application.put_env(:bike_brigade, BikeBrigade.Tasks.MailchimpImporter, saved_env)
      end)
    end

    test "is successful when all required attributes are valid" do
      assert Riders.get_rider_by_email(@member[:email_address]) == nil
      FakeMailchimp.add_members(@list_id, [@member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      r = Riders.get_rider_by_email(@member[:email_address])

      assert r.name == "Morty"
      assert r.location.address == "1508 Davenport Rd"
    end

    test "handles case where phone is invalid" do
      invalid_attrs = put_in(@member, [:merge_fields, :PHONEYUI_], "oops")
      FakeMailchimp.add_members(@list_id, [invalid_attrs])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      assert Riders.get_rider_by_email(@member[:email_address]) == nil

      call = FakeSlack.get_last_call()
      assert call[:body] =~ "An error ocurred when importing dispatcher@example.com"
    end

    test "handles case where address is invalid" do
      invalid_attrs = put_in(@member, [:merge_fields, :TEXTYUI_3], "oops")
      FakeMailchimp.add_members(@list_id, [invalid_attrs])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      r = Riders.get_rider_by_email(@member[:email_address])
      assert r.name == "Morty"

      # The rider has a default location
      assert r.location.address == "1 Front Street West"

      # We alert on slack
      call = FakeSlack.get_last_call()
      assert call[:body] =~ "We had trouble with the address for Morty."

      # We tag the rider
      assert [%{name: "invalid_location"}] = Repo.preload(r, :tags).tags
    end

    test "sends a welcome SMS when a new rider is created" do
      FakeMailchimp.add_members(@list_id, [@member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      rider = Riders.get_rider_by_email(@member[:email_address])
      messages = Messaging.list_sms_messages()

      welcome = Enum.find(messages, &(&1.to == rider.phone && !&1.incoming))
      assert welcome != nil
      assert welcome.body =~ "Hello! This is the Bike Brigade number"
    end

    test "updates riders" do
      FakeMailchimp.add_members(@list_id, [@member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      FakeMailchimp.clear_members(@list_id)

      FakeMailchimp.add_members(@list_id, [
        put_in(@member, [:merge_fields, :FNAME], "Mortimus")
      ])

      assert {:ok, _} = MailchimpImporter.sync_riders()
      r = Riders.get_rider_by_email(@member[:email_address])
      assert r.name == "Mortimus"
    end

    test "reports a member whose email a user already has in another case and imports the rest" do
      fixture(:user, %{email: "Dispatcher@Example.com"})
      # FakeMailchimp keys members by :email, which @member leaves out
      other =
        Map.merge(@member, %{
          id: "456",
          email: "rick@example.com",
          email_address: "rick@example.com"
        })

      other = put_in(other, [:merge_fields, :PHONEYUI_], "647-555-5556")
      FakeMailchimp.add_members(@list_id, [@member, other])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      assert Riders.get_rider_by_email(@member[:email_address]) == nil
      assert Riders.get_rider_by_email("rick@example.com")
      assert_slack_message("a user already has the email dispatcher@example.com")
    end

    test "reports a taken email for a member with an invalid address without stopping the sync" do
      fixture(:user, %{email: "Bad-Address@Example.com"})

      member =
        %{@member | email_address: "bad-address@example.com"}
        |> put_in([:merge_fields, :TEXTYUI_3], "oops")

      FakeMailchimp.add_members(@list_id, [member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      assert Riders.get_rider_by_email("bad-address@example.com") == nil
      assert_slack_message("a user already has the email bad-address@example.com")
    end

    test "still flags an invalid address when the welcome text fails" do
      FakeSmsService.fail_sends_to("+16475550199")

      member =
        %{@member | email_address: "unreachable@example.com"}
        |> put_in([:merge_fields, :PHONEYUI_], "647-555-0199")
        |> put_in([:merge_fields, :TEXTYUI_3], "oops")

      FakeMailchimp.add_members(@list_id, [member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      rider = Riders.get_rider_by_email("unreachable@example.com")
      assert rider.location.address == "1 Front Street West"
      assert [%{name: "invalid_location"}] = Repo.preload(rider, :tags).tags
      assert_slack_message("couldn't text the welcome message to unreachable@example.com")
    end

    test "reports a member whose email another rider already has and imports the rest" do
      by_phone = fixture(:rider, %{phone: "+16475555555"})
      by_email = fixture(:rider, %{email: "taken-by-rider@example.com"})
      member = %{@member | email_address: "taken-by-rider@example.com"}

      other =
        Map.merge(@member, %{
          id: "789",
          email: "summer@example.com",
          email_address: "summer@example.com"
        })
        |> put_in([:merge_fields, :PHONEYUI_], "647-555-5557")

      FakeMailchimp.add_members(@list_id, [member, other])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      assert Riders.get_rider!(by_phone.id).email == by_phone.email
      assert Riders.get_rider!(by_email.id).email == "taken-by-rider@example.com"
      assert Riders.get_rider_by_email("summer@example.com")
      assert_slack_message("another rider already has the email taken-by-rider@example.com")
    end

    test "reports a member whose phone number a user already has" do
      fixture(:user, %{phone: "+16475555555"})
      FakeMailchimp.add_members(@list_id, [@member])

      assert {:ok, _} = MailchimpImporter.sync_riders()

      assert Riders.get_rider_by_email(@member[:email_address]) == nil
      assert_slack_message("a user already has the phone number +16475555555")
    end
  end

  # Slack messages are posted from a task, so they may arrive after the sync returns.
  # FakeSlack keeps every test's calls, so match on text only this test's member produces.
  defp assert_slack_message(text, attempts \\ 50) do
    cond do
      Enum.any?(FakeSlack.get_calls(), &(&1.body =~ text)) ->
        :ok

      attempts > 0 ->
        Process.sleep(10)
        assert_slack_message(text, attempts - 1)

      true ->
        flunk("no Slack message containing #{inspect(text)}")
    end
  end
end
