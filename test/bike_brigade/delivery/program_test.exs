defmodule BikeBrigade.Delivery.ProgramTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.Delivery.Program

  doctest Program, import: true

  describe "short_code/1" do
    test "uses the short name when one is set" do
      assert Program.short_code(%Program{name: "Fort York Foodbank", short_code: "FY"}) == "FY"
    end

    test "falls back to initials from the name" do
      assert Program.short_code(%Program{name: "Fort York Foodbank", short_code: nil}) == "FYF"
      assert Program.short_code(%Program{name: "Bike Pirates", short_code: ""}) == "BP"
    end
  end

  describe "changeset/2 short_code" do
    @base %{name: "Fort York Foodbank", start_date: ~D[2026-01-01]}

    test "trims and upcases it" do
      changeset = Program.changeset(%Program{}, Map.put(@base, :short_code, " fy "))
      assert Ecto.Changeset.get_change(changeset, :short_code) == "FY"
    end

    test "stores blank as nil" do
      changeset = Program.changeset(%Program{short_code: "FY"}, Map.put(@base, :short_code, "  "))
      assert changeset.valid?
      assert Ecto.Changeset.get_field(changeset, :short_code) == nil
    end

    test "allows at most 5 characters" do
      changeset = Program.changeset(%Program{}, Map.put(@base, :short_code, "TOOLONG"))
      refute changeset.valid?
      assert %{short_code: [_]} = errors_on(changeset)
    end
  end

  describe "changeset/2 recipient_text_item" do
    @base %{name: "Fort York Foodbank", start_date: ~D[2026-01-01]}

    test "allows at most 255 characters, the size of its column" do
      ok =
        Program.changeset(
          %Program{},
          Map.put(@base, :recipient_text_item, String.duplicate("a", 255))
        )

      assert ok.valid?

      too_long =
        Program.changeset(
          %Program{},
          Map.put(@base, :recipient_text_item, String.duplicate("a", 256))
        )

      refute too_long.valid?
      assert %{recipient_text_item: [_]} = errors_on(too_long)
    end
  end

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end)
  end
end
