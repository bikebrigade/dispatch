defmodule BikeBrigade.Delivery.Program do
  use BikeBrigade.Schema
  import Ecto.Changeset
  import EctoEnum
  import Crontab.CronExpression

  alias BikeBrigade.Delivery.{Item, Campaign, ProgramLatestCampaign}

  defenum(SpreadsheetLayout,
    foodshare: "foodshare",
    map: "map"
  )

  defmodule Schedule do
    use BikeBrigade.Schema

    embedded_schema do
      field :cron, Ecto.Cron, default: ~e[0 12 * * 3 *]
      field :duration, :integer, default: 60
    end

    def changeset(schedule, attrs \\ %{}) do
      schedule
      |> cast(attrs, [:cron, :duration])
      |> validate_required([:cron, :duration])
    end
  end

  schema "programs" do
    field :name, :string
    field :short_code, :string
    field :recipient_text_item, :string
    field :contact_name, :string
    field :contact_email, :string
    field :contact_phone, BikeBrigade.EctoPhoneNumber.Canadian
    field :campaign_blurb, :string
    field :description, :string
    field :spreadsheet_layout, SpreadsheetLayout, default: :foodshare
    field :active, :boolean, default: true
    field :start_date, :date
    field :photo_description, :string
    field :photos, {:array, :string}, default: []

    # Default to public false before we launch
    field :public, :boolean, default: false
    field :hide_pickup_address, :boolean, default: false
    field :slack_channel_id, :string
    field :send_delivery_summaries, :boolean, default: false

    # TODO: this is me trying out virtual fields again
    field :campaign_count, :integer, virtual: true

    embeds_many :schedules, Schedule, on_replace: :delete

    has_one :program_latest_campaign, ProgramLatestCampaign
    has_one :latest_campaign, through: [:program_latest_campaign, :campaign]

    belongs_to :lead, BikeBrigade.Accounts.User, on_replace: :nilify
    has_many :campaigns, Campaign, preload_order: [desc: :delivery_start]

    has_many :items, Item, on_replace: :delete_if_exists
    belongs_to :default_item, Item

    timestamps()
  end

  @doc false
  def changeset(program, attrs) do
    program
    |> cast(attrs, [
      :active,
      :name,
      :short_code,
      :recipient_text_item,
      :contact_name,
      :contact_email,
      :contact_phone,
      :campaign_blurb,
      :default_item_id,
      :description,
      :lead_id,
      :public,
      :hide_pickup_address,
      :slack_channel_id,
      :spreadsheet_layout,
      :start_date,
      :photo_description,
      :photos,
      :send_delivery_summaries
    ])
    |> validate_required([:name, :start_date])
    |> update_change(:short_code, &normalize_short_code/1)
    |> validate_length(:short_code, max: 5)
    |> validate_length(:recipient_text_item, max: 255)
    |> foreign_key_constraint(:lead_id)
    |> cast_embed(:schedules)
    |> cast_assoc(:items)
  end

  defp normalize_short_code(nil), do: nil

  defp normalize_short_code(short_code) do
    case short_code |> String.trim() |> String.upcase() do
      "" -> nil
      short_code -> short_code
    end
  end

  @short_code_stopwords ~w(a an and at for in of on the to)

  @doc """
  The code shown for a program on the delivery sign-up map: its `short_code` if set,
  otherwise initials made from `name`.

      iex> short_code("Fort York Foodbank")
      "FYF"
      iex> short_code("The 519")
      "519"
      iex> short_code("Seeds of Hope")
      "SH"
      iex> short_code("Lighthouse")
      "LIG"
  """
  def short_code(%__MODULE__{short_code: short_code}) when short_code not in [nil, ""],
    do: short_code

  def short_code(%__MODULE__{name: name}), do: short_code(name)

  def short_code(name) when is_binary(name) do
    words =
      name
      |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
      |> Enum.reject(&(String.downcase(&1) in @short_code_stopwords))

    case words do
      [] ->
        "?"

      [word] ->
        word |> String.slice(0, 3) |> String.upcase()

      words ->
        case Enum.find(words, &String.match?(&1, ~r/^\d+$/)) do
          nil ->
            words |> Enum.map(&String.first/1) |> Enum.take(4) |> Enum.join() |> String.upcase()

          number ->
            number
        end
    end
  end
end
